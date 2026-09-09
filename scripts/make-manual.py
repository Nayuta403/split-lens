#!/usr/bin/env python3
"""Build the SplitLens device manual from existing, unmodified QA evidence."""

import argparse
from collections import OrderedDict
from datetime import datetime, timezone, timedelta
import json
import math
from pathlib import Path
import re
import shutil
import subprocess
import sys


TZ = timezone(timedelta(hours=8))
ID = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$")
EXECUTED = {"passed", "failed"}
STATUSES = EXECUTED | {"blocked", "not_run"}
GROUPS = {
    "availability": ("开始使用与兼容提示", "了解当前设备是否能拍摄，并在条件变化后重新检测。", ["已安装本次测试版本"]),
    "layouts": ("选择分屏构图", "选择上下、左右、对角线或画中画布局。", ["打开拍摄页；选项检查不代表真实双摄输出通过"]),
    "aspect": ("调整画面比例", "为竖屏、方形或横屏作品选择合适的画幅。", ["尚未开始录像"]),
    "save-mode": ("选择合并或分轨保存", "选择一个合成作品，或保留前后各一份素材。", ["尚未开始录像；真实文件产出另行验证"]),
    "quality": ("选择设备支持的画质", "查看可用画质，并识别当前设备不能使用的选项。", ["设备能力检测已完成"]),
    "library": ("查看空作品库", "查看本地作品入口，在没有作品时返回拍摄。", ["本段开始时应用内作品库为空"]),
    "settings": ("调整拍摄偏好", "设置前摄镜像、录音、边框和画中画大小。", ["拍摄或录像已停止"]),
    "presets": ("保存与管理构图预设", "保存当前构图，重新应用、重开后恢复或删除测试预设。", ["打开设置与预设；使用隔离测试名称"]),
    "compatibility": ("了解保存与兼容边界", "了解双摄要求、照片取帧、本地存储和分轨音轨说明。", ["打开设置与预设并向下滚动"]),
    "library-fixture": ("查看测试作品", "用明确标记的测试素材检查作品浏览和视频回看。", ["已导入隔离 fixture；这些素材不是本机双摄拍摄"]),
    "library-save": ("另存作品到系统相册", "保存已有作品，并检查取消时本地作品仍保留。", ["已有可打开的测试作品"]),
    "library-delete": ("删除应用内作品", "确认删除或取消删除，并检查本地作品列表。", ["仅操作本次隔离测试作品"]),
    "failure": ("走查中断记录", "保留本次实际失败与当时画面，便于定位和复查。", []),
}

BLOCKED = [
    ("custom-preset-keyboard", "自定义预设名称输入", "模拟器输入法首次初始化进入隐私设置界面；本轮已取消，没有完成自定义名称输入。默认命名预设保存、应用、重开恢复和删除另有实际操作证据。"),
    ("real-dual-camera", "真实前后双摄、交换、焦段与构图输出", "当前模拟器没有可用前后双摄组合；菜单选择通过不等于真实取景和构图输出通过。"),
    ("real-photo-capture", "真实双路照片取帧与合并／分轨保存", "缺少支持并发双摄的真机，未执行真实拍摄；fixture、GPU 图案和仓库测试不能替代。"),
    ("real-video-capture", "真实录像编码、前后分轨与音轨", "未完成真机前后取景、录像停止、双文件时长与声音验证；录屏和生成的视频 fixture 不代表摄影录像通过。"),
    ("physical-device", "真机签名安装、长录像与性能", "本轮仅有模拟器，真机签名安装、功耗、温升及长录像性能未验证。"),
    ("lower-os-device", "较低系统版本安装与兼容提示", "未连接 API 17／18 等较低版本设备；编译下限或静态分支不等于低版本设备实测。"),
    ("camera-permissions", "相机／麦克风授权拒绝与恢复", "本轮设备无双摄，未完成可拍摄设备的权限拒绝、设置授权、静音录制和占用恢复路径。"),
    ("capture-lifecycle", "拍摄中前后台与中断恢复", "没有真实双摄录像会话，未执行录像期间切后台、快速返回、占用和存储失败恢复。"),
]

PENDING = [
    ("library-fixture", "作品照片查看、分轨切换与视频回看", "当前走查没有带截图和录屏的作品回看轨迹；仓库自测不能替代。"),
    ("library-save", "系统相册保存与取消", "当前走查未包含系统相册实际保存和取消的配对证据。"),
    ("library-delete", "作品删除、取消与缩略图刷新", "当前走查未包含作品删除、取消和返回拍摄页的配对证据。"),
]


class EvidenceError(ValueError):
    pass


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        raise EvidenceError(f"不能读取 JSON {path}: {exc}") from exc


def number(value, label, positive=False):
    if (isinstance(value, bool) or not isinstance(value, (int, float))
            or not math.isfinite(value) or (positive and value <= 0)):
        raise EvidenceError(f"{label} 必须是有限{'正' if positive else ''}数")
    return float(value)


def nonempty(value, label):
    if not isinstance(value, str) or not value.strip():
        raise EvidenceError(f"{label} 不能为空")
    return value


def local_file(root, value, label):
    value = nonempty(value, label)
    path = Path(value)
    if (path.is_absolute() or ".." in path.parts or ":" in value or "\\" in value
            or any(ord(char) < 32 for char in value)):
        raise EvidenceError(f"{label} 必须是运行目录内的相对路径: {value}")
    resolved = (root / path).resolve()
    if not resolved.is_relative_to(root) or not resolved.is_file() or resolved.stat().st_size == 0:
        raise EvidenceError(f"{label} 缺失、为空或逃逸运行目录: {value}")
    return resolved


def iso(epoch):
    return datetime.fromtimestamp(epoch, TZ).isoformat(timespec="milliseconds")


def probe_recording(root, item, index, default_revision):
    rid = item.get("id", f"walkthrough-{index + 1}")
    if not isinstance(rid, str) or not ID.fullmatch(rid):
        raise EvidenceError(f"录屏 id 非法: {rid}")
    relative = item.get("file", "recordings/walkthrough.mp4")
    path = local_file(root, relative, "真实录屏")
    if path.suffix.lower() != ".mp4":
        raise EvidenceError("录屏必须是 MP4；请另存原始 MOV 并无重编码转封装，不能使用占位文件")
    ffprobe = shutil.which("ffprobe")
    if not ffprobe:
        raise EvidenceError("找不到 ffprobe，无法核对真实录屏时长和音轨")
    result = subprocess.run([ffprobe, "-v", "error", "-show_format", "-show_streams", "-of", "json", str(path)],
                            capture_output=True, text=True, timeout=40)
    if result.returncode:
        raise EvidenceError(f"录屏无法探测: {relative}: {result.stderr.strip()}")
    probed = json.loads(result.stdout)
    streams = probed.get("streams", [])
    if not any(stream.get("codec_type") == "video" for stream in streams):
        raise EvidenceError(f"录屏没有视频轨: {relative}")
    actual_duration = number(float(probed["format"]["duration"]), relative + " 实际时长", True)
    declared_duration = number(item.get("durationSeconds"), relative + " 声明时长", True)
    if abs(actual_duration - declared_duration) > 0.5:
        raise EvidenceError(f"录屏时长不一致 {relative}: metadata={declared_duration}, ffprobe={actual_duration}")
    has_audio = any(stream.get("codec_type") == "audio" for stream in streams)
    audio = item.get("audio", "none" if not has_audio else None)
    if audio not in {"none", "system", "microphone", "system+microphone"}:
        raise EvidenceError(f"{relative} 有音轨，请在 recording.json 声明已核实的 audio 来源")
    if (audio == "none") == has_audio:
        raise EvidenceError(f"{relative} 音轨存在性与 audio={audio} 冲突")
    start = number(item.get("startEpoch"), relative + " startEpoch", True)
    offset = number(item.get("timelineOffsetSeconds", 0), relative + " timelineOffsetSeconds")
    revision = nonempty(item.get("appRevision", default_revision), relative + " appRevision")
    return {"id": rid, "file": relative, "title": item.get("title", f"模拟器操作录屏 · 第 {index + 1} 段"),
            "durationSeconds": actual_duration, "audio": audio, "startedAt": iso(start),
            "stoppedAt": iso(start + actual_duration), "appRevision": revision,
            "startEpoch": start, "timelineOffsetSeconds": offset, "ffprobe": probed}


def chapter(step, previous_end, recordings, overrides):
    sid = step["id"]
    start = number(step.get("startedAt"), sid + ".startedAt", True)
    end = number(step.get("completedAt"), sid + ".completedAt", True)
    if end <= start:
        raise EvidenceError(f"步骤 {sid} 的结束时间不晚于开始时间")
    if sid in overrides:
        span = dict(overrides[sid])
        chosen = next((rec for rec in recordings if rec["id"] == span.get("recordingId")), None)
        if not chosen:
            raise EvidenceError(f"步骤 {sid} 的校准区间引用未知录屏")
        begin = number(span.get("startSeconds"), sid + ".startSeconds")
        finish = number(span.get("endSeconds"), sid + ".endSeconds")
        if not 0 <= begin < finish <= chosen["durationSeconds"]:
            raise EvidenceError(f"步骤 {sid} 的校准区间越界")
        return span, "已采用 recording.json 的逐步校准区间"
    desired_start = min(start, previous_end - 1) if previous_end is not None else start
    candidates = []
    for recording in recordings:
        anchor = recording["startEpoch"] - recording["timelineOffsetSeconds"]
        if anchor <= start < end <= anchor + recording["durationSeconds"]:
            begin = max(0, desired_start - anchor)
            finish = end - anchor
            candidates.append((max(0, anchor - desired_start), recording, begin, finish))
    if not candidates:
        raise EvidenceError(f"步骤 {sid} ({iso(start)} 至 {iso(end)}) 未完整落入任一录屏；补足重叠段或核对真实时轴，不能拼接冒充")
    clipped, selected, begin, finish = min(candidates, key=lambda candidate: candidate[0])
    note = "章节由原始 epoch 换算，向前扩至上一操作完成前 1 秒；需回看视频核准操作边界"
    if clipped:
        note += f"；前置上下文受该段起点截断 {clipped:.3f} 秒，必须确认动作仍完整"
    return {"recordingId": selected["id"], "startSeconds": begin, "endSeconds": finish}, note


def build_report(root, metadata, raw_steps, result, recordings):
    groups, seen, previous_end = OrderedDict(), set(), None
    overrides = metadata.get("videoRanges", {})
    if not isinstance(overrides, dict):
        raise EvidenceError("videoRanges 必须是以 step id 为键的对象")
    for raw in raw_steps:
        if not isinstance(raw, dict):
            raise EvidenceError("steps.json 中每一步必须是对象")
        sid, group = raw.get("id"), raw.get("group")
        if not isinstance(sid, str) or not ID.fullmatch(sid) or sid in seen:
            raise EvidenceError(f"重复或非法步骤 id: {sid}")
        if not isinstance(group, str) or not ID.fullmatch(group):
            raise EvidenceError(f"非法功能组 id: {group}")
        seen.add(sid)
        status = raw.get("status")
        if status not in STATUSES:
            raise EvidenceError(f"步骤状态非法: {sid}: {status}")
        step = {key: nonempty(raw.get(key), sid + "." + key) for key in ("action", "expected", "actual")}
        step.update({"id": sid, "status": status, "instruction": raw.get("instruction") or step["action"],
                     "screenshot": raw.get("screenshot"), "evidenceRef": f"steps.json#{sid}; evidence/commands.json"})
        if step["screenshot"] is not None:
            local_file(root, step["screenshot"], sid + " 原始截图")
        if status in EXECUTED:
            step["evidenceMode"] = raw.get("evidenceMode", "automated")
            step["video"], timing_note = chapter(raw, previous_end, recordings, overrides)
            step["capturedAt"] = iso(raw["completedAt"])
            step["dataResult"] = timing_note
            previous_end = number(raw["completedAt"], sid + ".completedAt", True)
        if raw.get("issues"):
            step["issues"] = raw["issues"]
        groups.setdefault(group, []).append(step)
    journeys, coverage = [], []
    for gid, steps in groups.items():
        title, purpose, prerequisites = GROUPS.get(gid, (gid, "按本次实际轨迹查看该功能的操作与结果。", []))
        journeys.append({"id": gid, "title": title, "category": "使用说明", "userGoal": purpose,
                         "purpose": purpose, "prerequisites": prerequisites, "steps": steps})
        for status in ("passed", "failed", "blocked", "not_run"):
            matching = [step for step in steps if step["status"] == status]
            if not matching:
                continue
            row = {"id": gid + "-" + status, "function": title, "status": status,
                   "evidenceStepIds": [step["id"] for step in matching]}
            if status not in EXECUTED:
                row["reason"] = "；".join(step["actual"] for step in matching)
            coverage.append(row)
    pending = list(BLOCKED)
    for gid, title, reason in PENDING:
        if gid not in groups:
            coverage.append({"id": gid + "-pending", "function": title, "status": "not_run", "reason": reason})
    for gid in ["availability", "layouts", "aspect", "save-mode", "quality", "library", "settings", "presets", "compatibility"]:
        if gid not in groups:
            coverage.append({"id": gid + "-pending", "function": GROUPS[gid][0], "status": "not_run", "reason": "本次轨迹未执行到该功能。"})
    blocked_steps = []
    for bid, title, reason in pending:
        blocked_steps.append({"id": "blocked-" + bid, "action": "等待对应设备与测试条件后执行", "expected": title + "得到实际验证",
                              "actual": reason, "status": "blocked", "screenshot": None})
        coverage.append({"id": bid, "function": title, "status": "blocked", "reason": reason,
                         "evidenceStepIds": ["blocked-" + bid]})
    journeys.append({"id": "unverified", "title": "仍待验证的拍摄能力", "category": "验证边界",
                     "userGoal": "了解哪些能力尚不能据此报告判断可用", "purpose": "将模拟器界面检查与真实设备拍摄结果分开。",
                     "prerequisites": ["后续连接支持前后双摄的真机"], "steps": blocked_steps})
    limitations = ["本报告为 HelloHarmonyPhone 模拟器操作记录，不是真机验收。",
                   "菜单、预设、空作品库或 fixture 回看通过，不代表前后双摄拍摄、实际照片/录像、音轨或性能通过。",
                   "截图按原文件引用，没有裁切、重绘或压缩；录屏保留各原始片段，不拼接替换失败片段。",
                   "录像时长和音轨存在性已由 ffprobe 核对；媒体内容、首帧时间与操作章节仍需采集方回看确认。"]
    if not metadata.get("timelineCalibrated", False):
        limitations.append("视频章节尚待校准：当前依据 epoch 与上一操作完成时间生成，不能据此宣称操作时段已逐项审阅。")
    for note in metadata.get("technicalEvidenceNotes", []):
        limitations.append("独立技术证据（不计为 UI 摄影通过）：" + nonempty(note, "technicalEvidenceNotes"))
    if result.get("passed") is False:
        limitations.append("原始走查脚本报告失败或中断：" + str(result.get("error", "查看 result.json")))
        if not any(step["status"] == "failed" for steps in groups.values() for step in steps):
            coverage.append({"id": "walkthrough-incomplete", "function": "走查脚本完整执行", "status": "blocked", "reason": "result.json 标记失败，未取得对应失败截图，保留中断事实。"})
    revisions = list(dict.fromkeys(recording["appRevision"] for recording in recordings))
    return {"profile": "device-manual", "title": "双景相机 · 使用说明与模拟器操作记录", "app": "双景相机 · SplitLens",
            "revision": "；".join(revisions), "generatedAt": datetime.now(TZ).isoformat(timespec="seconds"),
            "environment": "HelloHarmonyPhone / HarmonyOS 7 / API 26；简体中文；CLI 自动化操作；无可用前后双摄组合",
            "scope": "拍摄入口、兼容提示、构图/画幅/保存方式/画质、设置、预设和已有作品路径；真实摄影与真机验证保留受阻。",
            "inventoryComplete": metadata.get("inventoryComplete", False),
            "device": {"kind": "emulator", "name": "HelloHarmonyPhone", "serial": "127.0.0.1:5555", "osVersion": "HarmonyOS 7 / API 26"},
            "recordings": [{key: value for key, value in rec.items() if key not in {"ffprobe", "startEpoch", "timelineOffsetSeconds"}} for rec in recordings],
            "coverage": coverage, "journeys": journeys, "findings": [], "limitations": limitations}


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run", type=Path, help="含 steps.json、result.json、recording.json 和真实媒体的 QA 目录")
    parser.add_argument("--renderer", type=Path, default=Path.home() / ".codex/skills/user-journey-qa/scripts/render_report.py")
    args = parser.parse_args(argv)
    root = args.run.resolve()
    try:
        metadata, raw_steps, result = (read_json(root / name) for name in ("recording.json", "steps.json", "result.json"))
        if not isinstance(metadata, dict) or not isinstance(raw_steps, list) or not raw_steps or not isinstance(result, dict):
            raise EvidenceError("元数据、步骤或结果结构非法；不能生成空走查")
        local_file(root, "evidence/commands.json", "原始命令轨迹")
        values = metadata.get("recordings", [metadata])
        if not isinstance(values, list) or not values or any(not isinstance(item, dict) for item in values):
            raise EvidenceError("recordings 必须包含至少一段真实录屏")
        recordings = [probe_recording(root, item, index, metadata.get("appRevision")) for index, item in enumerate(values)]
        if len({rec["id"] for rec in recordings}) != len(recordings):
            raise EvidenceError("录屏 id 不能重复")
        report = build_report(root, metadata, raw_steps, result, recordings)
        if not args.renderer.is_file():
            raise EvidenceError(f"找不到已安装的报告生成器: {args.renderer}")
        # Validate through the shared renderer before replacing any report output.
        import importlib.util
        spec = importlib.util.spec_from_file_location("journey_renderer", args.renderer)
        renderer = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(renderer)
        renderer.validate(report, root)
        (root / "report.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        (root / "evidence/recordings-ffprobe.json").write_text(json.dumps({rec["id"]: rec["ffprobe"] for rec in recordings}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        completed = subprocess.run([sys.executable, str(args.renderer), str(root / "report.json"), "--output", str(root / "index.html"), "--image-mode", "linked"], check=False)
        if completed.returncode:
            return completed.returncode
        print(json.dumps({"html": str(root / "index.html"), "report": str(root / "report.json"),
                          "executedSteps": sum(step.get("status") in EXECUTED for journey in report["journeys"] for step in journey["steps"]),
                          "recordings": len(recordings), "timelineCalibrated": bool(metadata.get("timelineCalibrated", False)),
                          "notice": "已生成部分完成的模拟器手册；真实拍摄与真机验证仍受阻。"}, ensure_ascii=False))
        return 0
    except (EvidenceError, OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
