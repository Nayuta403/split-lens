#!/usr/bin/env python3
"""Build an explicitly exported DEBUG-only self-test variant, then restore the manifest."""
import argparse,json,pathlib,subprocess,time
p=argparse.ArgumentParser();p.add_argument('--device',required=True);args=p.parse_args()
root=pathlib.Path(__file__).resolve().parents[1];manifest=root/'entry/src/main/module.json5'
original=manifest.read_text();marker='"SelfTestAbility","srcEntry":"./ets/tests/SelfTestAbility.ets"'
if marker not in original:raise SystemExit('SelfTestAbility manifest marker changed; review before running.')
start=original.index(marker);end=original.index('}',start)
modified=original[:start]+original[start:end].replace('"exported":false','"exported":true')+original[end:]
try:
    manifest.write_text(modified)
    subprocess.run(['harmony','build','--modules','entry','--build-mode','debug'],cwd=root,check=True)
    subprocess.run(['hdc','-t',args.device,'shell','aa','force-stop','com.nayuta.splitlens'],check=True)
    subprocess.run(['harmony','run','--module','entry','--device',args.device,'--skip-build','--build-mode','debug','--ability','SelfTestAbility'],cwd=root,check=True)
    print('DEBUG self-test started; results: files/selftest/gpu-result.json and result.json. No camera validation is implied.')
finally:
    manifest.write_text(original)
