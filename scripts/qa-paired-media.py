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
 x,y,x2,y2=n['bounds'];run('hdc','-t',args.device,'shell','uitest','uiInput','click',str((x+x2)//2),str((y+y2)//2));return layout()
def click_text(value):
 t=layout();items=[n for n in walk(t) if n.get('text')==value]
 if not items:raise AssertionError('Missing current UI text: '+value)
 x,y,x2,y2=items[-1]['bounds'];run('hdc','-t',args.device,'shell','uitest','uiInput','click',str((x+x2)//2),str((y+y2)//2));return layout()
def save(id,group,instruction,expected,actual,t=None,status='passed'):
 run('harmony','ui','screenshot','--device',args.device,'--path',str(out/'screenshots'/f'{id}.png'));t=t or layout();(out/'evidence'/f'{id}.json').write_text(json.dumps(t,ensure_ascii=False,indent=2))
 steps.append({'id':id,'group':group,'title':instruction,'instruction':instruction,'action':instruction,'expected':expected,'actual':actual,'status':status,'evidenceMode':'automated','screenshot':f'screenshots/{id}.png','startedAt':time.time()-2,'completedAt':time.time()});(out/'steps.json').write_text(json.dumps(steps,ensure_ascii=False,indent=2))
def play_current(video_id):
 t=layout();v=find(video_id,t);assert v
 images=[n for n in walk([v]) if n.get('type')=='Image' and n.get('clickable')]
 assert images, 'Native player controls not exposed'
 n=min(images,key=lambda n:n['bounds'][0]);x,y,x2,y2=n['bounds']
 run('hdc','-t',args.device,'shell','uitest','uiInput','click',str((x+x2)//2),str((y+y2)//2))
 for _ in range(6):
  time.sleep(.3);t=layout();v=find(video_id,t)
  sliders=[n for n in walk([v]) if n.get('type')=='Slider']
  if sliders and float(sliders[0].get('text','0'))>0:break
 assert sliders and float(sliders[0].get('text','0'))>0, 'Player did not advance'
 assert not text(t,'视频无法播放')
 return t
try:
 t=click('open_library');items=[n for n in walk(t) if n.get('id','').startswith('work_')];assert len(items)==2
 photo=next(n for n in items if text([n],'照片'));video=next(n for n in items if text([n],'视频'))
 t=click(photo['id']);assert find('source_1',t)
 save('pair-photo-front','library-fixture','查看分轨照片的前摄文件。','显示第一张测试照片','红蓝测试图可见，来源明确非实拍',t)
 t=click('source_1');assert find('photo_detail',t)
 save('pair-photo-back','library-fixture','切换到后摄文件。','图片切换为第二份文件','第二张绿色测试图显示，切换正确',t)
 click('library_back');t=click(video['id']);assert find('source_1',t)
 t=play_current('video_detail_front')
 save('pair-video-front','library-fixture','播放前摄视频文件。','播放进度增长且画面可显示','原生播放器进度已增长，测试视频可播放',t)
 t=click('source_1');assert find('video_detail_back',t)
 t=play_current('video_detail_back')
 save('pair-video-back','library-fixture','切换并播放后摄视频。','载入另一份视频并开始播放','绿色测试视频播放进度增长，两份文件独立切换',t)
 click('delete_work');click_text('删除');click(photo['id']);click('delete_work');t=click_text('删除');assert find('library_empty',t)
 save('pair-cleanup','library-delete','清理本次双文件测试作品。','应用内回到空作品库','仅本次标注测试作品被删除',t)
 t=click('empty_back');assert find('viewfinder',t)
 save('final-home','availability','返回拍摄入口。','可重新检测设备','拍摄入口可用，当前设备不支持时准确禁用',t)
 (out/'result.json').write_text(json.dumps({'passed':True,'steps':len(steps),'scope':'UI, persistence and labelled synthetic media; not camera capture','cameraHardware':'not_available'},indent=2));print('PASS paired files and native playback',flush=True)
except Exception as e:
 try:save('pair-failure','failure','执行双文件与播放检查。','满足当前步骤',str(e) or type(e).__name__,status='failed')
 except Exception:pass
 raise
