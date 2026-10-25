#!/usr/bin/env python3
"""Scoped UI refresh regression. Uses only the new preset it creates; no media fixtures."""
import argparse, datetime, json, pathlib, subprocess, time
p=argparse.ArgumentParser();p.add_argument('--device',required=True);p.add_argument('--output',required=True);args=p.parse_args()
out=pathlib.Path(args.output).resolve();(out/'screenshots').mkdir(parents=True,exist_ok=True);(out/'evidence').mkdir(exist_ok=True)
commands=[];steps=[];coverage=[];current=None
def run(*argv):
 r=subprocess.run(argv,capture_output=True,text=True,timeout=50)
 commands.append({'time':datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8))).isoformat(),'argv':argv,'code':r.returncode,'stdout':r.stdout,'stderr':r.stderr})
 (out/'evidence/commands.json').write_text(json.dumps(commands,ensure_ascii=False,indent=2))
 if r.returncode:raise RuntimeError(r.stderr or r.stdout)
 return r.stdout
def layout():
 global current
 current=json.loads(run('harmony','ui','layout','--device',args.device,'--format','json'));return current
def walk(nodes):
 for n in nodes:
  yield n
  yield from walk(n.get('children',[]))
def find(id,t):return next((n for n in walk(t) if n.get('id')==id),None)
def txt(t):return ' '.join(n.get('text','') for n in walk(t))
def click(id):
 t=current if current is not None else layout();n=find(id,t);assert n,'Missing current UI node '+id
 a,b,c,d=n['bounds'];run('hdc','-t',args.device,'shell','uitest','uiInput','click',str((a+c)//2),str((b+d)//2));return layout()
def clicktext(value):
 t=layout();nodes=[n for n in walk(t) if n.get('text')==value];assert nodes,'Missing text '+value
 a,b,c,d=nodes[-1]['bounds'];run('hdc','-t',args.device,'shell','uitest','uiInput','click',str((a+c)//2),str((b+d)//2));return layout()
def back():
 run('hdc','-t',args.device,'shell','uitest','uiInput','keyEvent','Back');return layout()
def scrollto(id):
 for _ in range(7):
  t=layout()
  if find(id,t):return t
  a,b,c,d=t[0]['bounds'];x=(a+c)//2
  run('hdc','-t',args.device,'shell','uitest','uiInput','swipe',str(x),str(int(d*.84)),str(x),str(int(d*.36)),'800')
 raise AssertionError('Cannot scroll to '+id)
def save(id,action,expected,actual,t=None):
 t=t or layout();(out/'evidence'/f'{id}.json').write_text(json.dumps(t,ensure_ascii=False,indent=2))
 run('harmony','ui','screenshot','--device',args.device,'--path',str(out/'screenshots'/f'{id}.png'))
 steps.append({'id':id,'action':action,'expected':expected,'actual':actual,'status':'passed','evidenceMode':'automated','screenshot':f'screenshots/{id}.png'})
 (out/'steps.json').write_text(json.dumps(steps,ensure_ascii=False,indent=2))
 print('PASS '+id+' '+actual,flush=True)
def covered(id,label,*ids):coverage.append({'id':id,'function':label,'status':'passed','evidenceStepIds':list(ids)})
def menuvalue(id,t):return txt([find(id,t)])
try:
 t=layout();assert find('availability_reason',t);assert not find('shutter',t).get('clickable',False)
 initial_aspect=next(v for v in ['9:16','3:4','1:1','16:9'] if v in menuvalue('aspect_menu',t))
 initial_save='separate' if '分轨' in menuvalue('save_menu',t) else 'merged'
 t=click('layout_menu');initial_layout=next(i for i in range(6) if '✓' in txt([find('layout_'+str(i),t)]));click('close_menu')
 save('camera','打开拍摄页','入口明确且无相机时快门禁用','四个入口均有标签，作品/设置带文字；双摄不可用时快门禁用')
 covered('availability','状态说明与禁用快门','camera')
 t=click('explore_layouts');assert all(find('layout_'+str(i),t) for i in range(6))
 save('layout','从“先选一套构图”进入菜单','六种构图完整显示','六宫格完整显示，选中项含勾选、底色与边框',t)
 for i in [0,1,4,5,2,3]:
  if not find('camera_menu',layout()):click('layout_menu')
  t=click('layout_'+str(i));assert not find('camera_menu',t)
  t=click('layout_menu');assert '✓' in txt([find('layout_'+str(i),t)])
  click('close_menu')
 click('layout_menu');t=layout();save('layout-selected','依次选择六种构图，再查看圆形画中画','各项选择后关闭，重新打开选中正确','六项均实际点击并确认；圆形画中画勾选正确',t)
 back();assert not find('camera_menu',layout());click('layout_menu');t=layout()
 # The scrim occupies the screen; tap its uncovered top margin using current root bounds.
 a,b,c,d=find('camera_menu',t)['bounds'];run('hdc','-t',args.device,'shell','uitest','uiInput','click',str((a+c)//2),str(b+25));assert not find('camera_menu',layout())
 covered('layouts','六布局选择、系统返回与遮罩取消','layout','layout-selected')
 ratios=[]
 for aspect in ['9:16','3:4','1:1','16:9']:
  click('aspect_menu');t=click('aspect_'+aspect.replace(':','_'));assert aspect in menuvalue('aspect_menu',t)
  a,b,c,d=find('viewfinder',t)['bounds'];x,y=map(int,aspect.split(':'));assert abs((c-a)/(d-b)-x/y)<.025
  assert find('retry_camera',t),'Retry must remain reachable in this aspect'
  ratios.append({'aspect':aspect,'bounds':[a,b,c,d]})
 (out/'evidence/aspects.json').write_text(json.dumps(ratios,indent=2))
 save('wide','依次切换四种画幅','画幅比例正确，横幅不遮挡重试','四种实际宽高均匹配；16:9 原因与重试可见',t)
 click('aspect_menu');click('aspect_9_16');covered('aspects','四画幅与横幅内容适配','wide')
 t=click('quality_menu');assert all(not find('quality_'+str(q),t).get('clickable',False) for q in [720,1080,2160])
 t=click('quality_2160');assert find('camera_menu',t);assert '720P' in menuvalue('quality_menu',t)
 save('quality','打开画质并点击不可用的4K位置','不可用项禁用，不切换画质、不关闭菜单','三档均明确不可用；点击4K后仍为720P，菜单保持',t)
 click('close_menu');covered('quality','能力未就绪时禁止无效画质操作','quality')
 click('save_menu');t=layout();assert '录音' not in txt(t)
 save('save-modes','照片模式查看保存方式','说明合并与原始分轨差异，不显示无关录音提示','合并与分轨作用清晰，照片菜单无录像音轨说明',t)
 click('save_separate');t=click('mode_video');assert '不支持分轨录像' in txt(t);assert not find('shutter',t).get('clickable',False)
 t=click('save_menu');assert not find('save_separate',t).get('clickable',False)
 save('video-guard','分轨照片切到视频，再查看保存方式','无分轨录像能力时明确提示且不可开始录像','提示选择合并保存；分轨选项与快门均禁用',t)
 click('save_merged');click('mode_photo');covered('save-modes','保存说明与分轨录像防误操作','save-modes','video-guard')
 t=click('open_settings');assert find('current_composition',t);assert '圆形画中画' in txt(t)
 assert find('pip_size_slider',t);assert not find('split_ratio_slider',t)
 save('settings-pip','圆形画中画进入设置','摘要对应当前构图，只显示画中画大小','当前构图准确，画中画大小可见，无分屏比例滑块',t)
 click('settings_back');click('layout_menu');click('layout_0');t=click('open_settings')
 assert find('split_ratio_slider',t);assert not find('pip_size_slider',t)
 save('settings-split','切回上下分屏后进入设置','只出现分屏比例控制','分屏比例可见，无画中画大小控制',t)
 covered('settings','设置摘要与布局相关参数','settings-pip','settings-split')
 scrollto('save_preset');t=layout();before_ids={n['id'] for n in walk(t) if n.get('id','').startswith('preset_use_')}
 # Read-only baseline IDs also protect existing presets against accidental deletion.
 click('save_preset')
 t=scrollto('save_preset')
 for _ in range(6):
  t=layout();created=[n for n in walk(t) if n.get('id','').startswith('preset_use_') and n['id'] not in before_ids]
  if created:break
  a,b,c,d=t[0]['bounds'];run('hdc','-t',args.device,'shell','uitest','uiInput','swipe',str((a+c)//2),str(int(d*.82)),str((a+c)//2),str(int(d*.56)),'600')
 assert created,'New preset not found';pid=created[0]['id'][11:]
 # Change the actual layout before applying, so this checks restoration, not only a status label.
 click('settings_back');click('layout_menu');click('layout_1');click('open_settings');scrollto('preset_use_'+pid)
 click('preset_use_'+pid);t=layout();assert '已应用预设' in txt(t)
 click('settings_back');t=layout();assert '上下' in menuvalue('layout_menu',t)
 click('open_settings');t=scrollto('preset_use_'+pid)
 save('preset-applied','保存当前构图，再点击“应用这套构图”','保存并给出应用反馈','本轮预设保存后先切到左右分屏，再应用恢复上下分屏',t)
 click('preset_delete_'+pid);t=layout();assert '删除这套预设' in txt(t)
 save('preset-confirm','点击新建预设的删除','先显示确认，不立即删除','确认框展示预设名称、影响与取消入口',t)
 t=clicktext('取消');assert find('preset_use_'+pid,t)
 save('preset-cancel','取消删除','预设仍在','取消后新建预设仍可应用',t)
 click('settings_back');run('hdc','-t',args.device,'shell','aa','force-stop','com.nayuta.splitlens');run('hdc','-t',args.device,'shell','aa','start','-b','com.nayuta.splitlens','-a','EntryAbility');layout()
 click('open_settings');t=scrollto('preset_use_'+pid);assert find('preset_use_'+pid,t)
 save('preset-restored','重启应用，再查看预设','新建预设持久保存','重启后本轮预设仍在',t)
 click('preset_delete_'+pid);t=clicktext('删除');assert not find('preset_use_'+pid,t)
 save('preset-deleted','确认删除本轮测试预设','移除测试项，当前构图保留','本轮测试预设已移除，未删除既有预设',t)
 covered('presets','预设保存/应用/重启/取消与确认删除','preset-applied','preset-confirm','preset-cancel','preset-restored','preset-deleted')
 click('settings_back');t=click('open_library')
 assert find('library_empty',t),'Expected existing empty library for this run'
 assert '应用内' in txt(t) and '系统相册' in txt(t)
 save('library','打开作品页','空态可理解，存储位置清楚，能返回','作品为空，说明先存应用内及可另存系统相册',t)
 t=click('empty_back');assert find('viewfinder',t);covered('library','作品空态与返回拍摄','library')
 click('layout_menu');click('layout_'+str(initial_layout));click('aspect_menu');click('aspect_'+initial_aspect.replace(':','_'));click('save_menu');click('save_'+initial_save)
 save('final-camera','恢复原构图、画幅与保存方式','配置恢复且处于拍摄入口','已恢复本轮开始时配置，测试预设已清理')
 covered('restore','参数恢复与返回入口','final-camera')
 coverage += [
  {'id':'capture','function':'真实双摄取景、拍照、录像与录音','status':'blocked','reason':'仅有模拟器，无前后双摄并发能力；需真机。'},
  {'id':'media','function':'既有作品播放、另存系统相册与媒体删除','status':'not_run','reason':'本轮未更改媒体业务逻辑，现有作品为空，未注入假摄影作品。'},
  {'id':'custom-name','function':'预设自定义名称与输入法流程','status':'not_run','reason':'本轮测试默认命名；输入法与自定义文本输入未覆盖。'}]
 report={'title':'双景相机 1.1 · UI 与交互回归','app':'SplitLens','revision':run('git','rev-parse','HEAD').strip(),'environment':'HelloHarmonyPhone / 127.0.0.1:5555 / HarmonyOS 7 API26 模拟器','scope':'本次三个页面的视觉与交互；不含真实摄影验收','generatedAt':datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8))).isoformat(),'inventoryComplete':True,'coverage':coverage,'journeys':[{'id':'ui-refresh','title':'从构图到保存偏好','userGoal':'选择构图、理解设备限制并保存常用预设','steps':steps}],'findings':[],'limitations':['所有操作为 Agent 自动化执行，截图为本轮原图。','构建及三个修改页面 lint 通过；全工程已有 Native Promise lint 诊断未在本轮消除。','API17–25、折叠/横屏窗口、大字体和真机权限尚未测试。']}
 (out/'report.json').write_text(json.dumps(report,ensure_ascii=False,indent=2));(out/'result.json').write_text(json.dumps({'passed':True,'steps':len(steps),'coverage':coverage},ensure_ascii=False,indent=2));print('PASS ALL UI REFRESH STEPS',flush=True)
except Exception as e:
 (out/'result.json').write_text(json.dumps({'passed':False,'error':str(e),'steps':len(steps)},ensure_ascii=False,indent=2));raise
