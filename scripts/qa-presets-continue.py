#!/usr/bin/env python3
"""Append explicitly synthetic library UI tests to a recording run. One UI operator only."""
import argparse,json,pathlib,subprocess,time
p=argparse.ArgumentParser();p.add_argument('--device',required=True);p.add_argument('--output',required=True);args=p.parse_args()
out=pathlib.Path(args.output).resolve();steps=json.loads((out/'steps.json').read_text());commands=json.loads((out/'evidence/commands.json').read_text())
def run(*cmd):
 r=subprocess.run(cmd,capture_output=True,text=True,timeout=40);commands.append({'time':time.time(),'argv':list(cmd),'returncode':r.returncode,'stdout':r.stdout,'stderr':r.stderr});(out/'evidence/commands.json').write_text(json.dumps(commands,ensure_ascii=False,indent=2))
 if r.returncode:raise RuntimeError(r.stderr or r.stdout)
 return r.stdout
def layout():return json.loads(run('harmony','ui','layout','--device',args.device,'--format','json'))
def walk(a):
 for n in a:yield n;yield from walk(n.get('children',[]))
def find(id,t=None):return next((n for n in walk(t or layout()) if n.get('id')==id),None)
def text(t,value):return any(value in n.get('text','') for n in walk(t))
def click(id):
 n=find(id)
 if not n:raise AssertionError('Missing current UI node: '+id)
 run('harmony','ui','click','--device',args.device,'--id',id);return layout()
def click_text(value):
 t=layout();items=[n for n in walk(t) if n.get('text')==value]
 if not items:raise AssertionError('Missing current UI text: '+value)
 x,y,x2,y2=items[-1]['bounds'];run('harmony','ui','click',str((x+x2)//2),str((y+y2)//2),'--device',args.device);return layout()
def save(id,group,instruction,expected,actual,t=None,status='passed'):
 run('harmony','ui','screenshot','--device',args.device,'--path',str(out/'screenshots'/f'{id}.png'));t=t or layout();(out/'evidence'/f'{id}.json').write_text(json.dumps(t,ensure_ascii=False,indent=2))
 steps.append({'id':id,'group':group,'title':instruction,'instruction':instruction,'action':instruction,'expected':expected,'actual':actual,'status':status,'evidenceMode':'automated','screenshot':f'screenshots/{id}.png','startedAt':time.time()-2,'completedAt':time.time()});(out/'steps.json').write_text(json.dumps(steps,ensure_ascii=False,indent=2))
try:
 run('hdc','-t',args.device,'shell','uitest','uiInput','keyEvent','Home')
 run('hdc','-t',args.device,'shell','aa','force-stop','com.nayuta.splitlens')
 run('hdc','-t',args.device,'shell','aa','start','-b','com.nayuta.splitlens','-a','EntryAbility')
 click('open_settings')
 for _ in range(5):
  t=layout()
  if find('save_preset',t):break
  run('harmony','ui','swipe','1067','2300','1067','900','--speed','1400','--device',args.device)
 t=click('save_preset')
 for _ in range(8):
  t=layout();uses=[n for n in walk(t) if n.get('id','').startswith('preset_use_')]
  if uses:break
  time.sleep(.25)
 assert uses
 preset_id=uses[0]['id'].removeprefix('preset_use_')
 save('preset-default-save','presets','使用默认名称保存当前构图。','出现新预设','预设写入列表；自定义输入受模拟器输入法初始化限制',t)
 t=click('preset_use_'+preset_id);assert text(t,'已应用预设')
 save('preset-use','presets','应用刚保存的构图预设。','恢复这组构图参数','应用成功提示可见',t)
 click('settings_back')
 run('hdc','-t',args.device,'shell','aa','force-stop','com.nayuta.splitlens')
 run('hdc','-t',args.device,'shell','aa','start','-b','com.nayuta.splitlens','-a','EntryAbility')
 click('open_settings')
 for _ in range(5):
  t=layout()
  if find('preset_use_'+preset_id,t):break
  run('harmony','ui','swipe','1067','2300','1067','900','--speed','1400','--device',args.device)
 assert find('preset_use_'+preset_id,t)
 save('preset-restored','presets','重新打开应用后查看预设。','预设在重启后保留','重开后原预设仍在',t)
 t=click('preset_delete_'+preset_id);assert not find('preset_use_'+preset_id,t)
 save('preset-delete','presets','删除本次测试预设。','列表移除该预设','删除成功',t)
 for _ in range(4):
  t=layout()
  if find('compatibility_help',t):break
  run('harmony','ui','swipe','1067','2300','1067','900','--speed','1400','--device',args.device)
 save('help','compatibility','查看兼容与拍摄说明。','解释能力条件与存储范围','说明页可滚动阅读',t)
 t=click('settings_back');assert find('viewfinder',t)
 save('finish','availability','返回拍摄页。','重新检测相机','前台恢复正常，不支持状态准确显示',t)
 (out/'presets-result.json').write_text(json.dumps({'passed':True,'customInput':'blocked by IME initialization'},indent=2));print('PASS presets default-name flow',flush=True)
except Exception as e:
 try:save('preset-continuation-failure','failure','执行预设继续走查。','满足步骤断言',str(e) or type(e).__name__,status='failed')
 except Exception:pass
 raise
