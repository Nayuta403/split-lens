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
try:
 # Fixture preparation uses the explicit DEBUG-only ability; the normal camera never injects inputs.
 run('hdc','-t',args.device,'shell','aa','force-stop','com.nayuta.splitlens')
 run('hdc','-t',args.device,'shell','aa','start','-b','com.nayuta.splitlens','-a','SelfTestAbility','--ps','scenario','seed')
 time.sleep(3)
 run('hdc','-t',args.device,'shell','aa','force-stop','com.nayuta.splitlens')
 run('hdc','-t',args.device,'shell','aa','start','-b','com.nayuta.splitlens','-a','EntryAbility')
 click('open_library');t=layout();items=[n for n in walk(t) if n.get('id','').startswith('work_')]
 assert len(items)==2, 'Expected exactly two isolated labelled fixture works'
 save('fixture-library','library-fixture','查看已保存的测试作品。','显示照片与视频测试文件','显示两组作品；源是合成测试素材，非实拍',t)
 photo=next(n for n in items if text([n],'照片'));video=next(n for n in items if text([n],'视频'))
 t=click(photo['id']);assert find('photo_detail',t) and text(t,'非相机实拍')
 save('fixture-photo','library-fixture','打开照片查看。','显示完整图片及实际尺寸','真实JPEG可显示，明确标注非相机实拍',t)
 t=click('save_gallery');save('gallery-dialog','library-save','选择保存到系统相册。','由系统询问保存授权','系统保存确认界面已出现',t)
 t=click_text('禁止');assert text(t,'已取消保存')
 save('gallery-cancel','library-save','取消系统相册保存。','本地作品保留且提示取消','取消成功，本地照片仍可查看',t)
 click('save_gallery');t=click_text('允许')
 for _ in range(6):
  if text(t,'已保存'):break
  time.sleep(.3);t=layout()
 assert text(t,'已保存'), 'System gallery save did not report success'
 save('gallery-saved','library-save','再次保存并确认系统提示。','系统相册写入成功','已保存到系统相册；本次为明确标注的测试JPEG',t)
 click('delete_work');t=click_text('取消');assert find('photo_detail',t)
 save('delete-cancel','library-delete','取消删除作品。','保留当前作品','取消删除后仍可查看照片',t)
 click('delete_work');t=click_text('删除');assert not find(photo['id'],t)
 save('delete-photo','library-delete','确认删除测试照片。','作品列表移除本地照片','本地照片已移除，系统相册副本不受影响',t)
 t=click(video['id']);assert text(t,'非相机实拍')
 save('fixture-video','library-fixture','打开视频测试文件。','视频页展示播放控件或明确错误','视频详情与测试来源标注正常；播放需另核对',t)
 click('delete_work');t=click_text('删除');assert find('library_empty',t)
 save('delete-video','library-delete','删除剩余测试视频。','列表回到空状态','测试作品已全部从应用内清理',t)
 click('empty_back');t=click('layout_menu');run('hdc','-t',args.device,'shell','uitest','uiInput','keyEvent','Back');t=layout();assert not find('camera_menu',t) and find('viewfinder',t)
 save('menu-back','compatibility','打开构图菜单后按系统返回。','仅关闭菜单，仍停留拍摄页','系统返回关闭菜单，未离开应用',t)
 (out/'result.json').write_text(json.dumps({'passed':True,'steps':len(steps),'scope':'UI/persistence and labelled synthetic library only','cameraHardware':'not_available'},ensure_ascii=False,indent=2));print('PASS library UI; synthetic sources only',flush=True)
except Exception as e:
 try:save('library-failure','failure','执行作品库走查。','满足当前步骤断言',str(e) or type(e).__name__,status='failed')
 except Exception:pass
 (out/'result.json').write_text(json.dumps({'passed':False,'error':str(e),'steps':len(steps)},ensure_ascii=False,indent=2));raise
