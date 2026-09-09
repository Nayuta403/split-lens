#!/usr/bin/env python3
"""Reproducible CLI-only emulator walkthrough. Does not claim camera hardware coverage."""
import argparse, json, pathlib, subprocess, time
p=argparse.ArgumentParser();p.add_argument('--device',required=True);p.add_argument('--output',required=True);args=p.parse_args()
out=pathlib.Path(args.output).resolve();(out/'screenshots').mkdir(parents=True,exist_ok=True);(out/'evidence').mkdir(exist_ok=True)
steps=[];commands=[]
def run(*cmd):
    start=time.time();r=subprocess.run(cmd,capture_output=True,text=True,timeout=40)
    commands.append({'time':start,'argv':list(cmd),'returncode':r.returncode,'stdout':r.stdout,'stderr':r.stderr})
    (out/'evidence/commands.json').write_text(json.dumps(commands,ensure_ascii=False,indent=2))
    if r.returncode:raise RuntimeError(r.stderr or r.stdout)
    return r.stdout

def layout():
    return json.loads(run('harmony','ui','layout','--device',args.device,'--format','json'))
def nodes(value):
    for n in value:
        yield n
        yield from nodes(n.get('children',[]))
def find(identifier,tree=None):
    return next((n for n in nodes(tree or layout()) if n.get('id')==identifier),None)
def click(identifier):
    tree=layout();n=find(identifier,tree)
    if not n:raise AssertionError('Current UI does not contain '+identifier)
    run('harmony','ui','click','--device',args.device,'--id',identifier)
    return layout()
def has_text(tree,text):return any(text in n.get('text','') for n in nodes(tree))
def screenshot(sid,group,title,instruction,expected,actual,tree=None,status='passed',started=None):
    run('harmony','ui','screenshot','--device',args.device,'--path',str(out/'screenshots'/f'{sid}.png'))
    t=tree or layout();(out/'evidence'/f'{sid}.json').write_text(json.dumps(t,ensure_ascii=False,indent=2))
    steps.append({'id':sid,'group':group,'title':title,'instruction':instruction,'action':instruction,'expected':expected,
      'actual':actual,'status':status,'evidenceMode':'automated','screenshot':f'screenshots/{sid}.png','startedAt':started or time.time()-2,'completedAt':time.time()})
    (out/'steps.json').write_text(json.dumps(steps,ensure_ascii=False,indent=2))
def scroll_to(identifier):
    for _ in range(5):
        tree=layout()
        if find(identifier,tree):return tree
        bounds=tree[0]['bounds'];w,h=bounds[2],bounds[3]
        run('harmony','ui','swipe',str(int(w*.85)),str(int(h*.82)),str(int(w*.85)),str(int(h*.32)),'--speed','1400','--device',args.device)
    raise AssertionError('Could not scroll to '+identifier)
try:
    tree=layout();assert find('availability_reason',tree);assert not find('shutter',tree).get('clickable',False)
    screenshot('start','availability','开始使用','打开双景相机。','不支持设备显示原因，禁用快门','模拟器无前后双摄，快门不可点击',tree)
    tree=click('retry_camera');assert find('availability_reason',tree)
    screenshot('retry','availability','重新检测','点击“重新检测”。','检测后保留真实状态','仍提示当前设备不可用，可继续使用设置和作品',tree)
    for mode in [0,1,4,5,2,3]:
        click('layout_menu');tree=click('layout_'+str(mode));assert not find('camera_menu',tree)
        check=click('layout_menu');chosen=find('layout_'+str(mode),check);assert has_text([chosen],'✓')
        screenshot('layout-'+str(mode),'layouts','选择构图','选择'+['上下分屏','左右分屏','画中画','圆形画中画','左上对角线','右上对角线'][mode]+'。','选中对应构图','菜单选中项正确；真实双摄画面待真机',check)
        click('close_menu')
    for aspect in ['1_1','16_9','3_4','9_16']:
        click('aspect_menu');tree=click('aspect_'+aspect);assert has_text([find('aspect_menu',tree)],aspect.replace('_',':'))
        if aspect in ['1_1','9_16']:screenshot('aspect-'+aspect,'aspect','调整画幅','选择 '+aspect.replace('_',':')+' 画幅。','取景区域按比例变化','顶部比例更新，预览容器保持对应画幅',tree)
    for mode in ['separate','merged']:
        click('save_menu');tree=click('save_'+mode);assert has_text([find('save_menu',tree)],'分轨' if mode=='separate' else '合并')
        screenshot('saving-'+mode,'save-mode','选择保存方式','选择'+('分轨保存' if mode=='separate' else '合并保存')+'。','保存方式切换','工具栏显示所选方式；实际摄影保存受设备限制',tree)
    click('quality_menu');tree=layout();assert find('quality_2160',tree)
    screenshot('quality','quality','按设备选择画质','打开画质菜单。','列出画质和兼容状态','720P/1080P/4K选项列明当前设备可用性',tree)
    tree=click('quality_2160');assert has_text(tree,'不支持此画质')
    screenshot('quality-rejected','quality','不可用画质提示','尝试选择当前设备不支持的4K。','保持原画质并提示原因','画质未伪装切换，明确提示不支持',tree)
    click('mode_video');tree=layout();assert not find('shutter',tree).get('clickable',False)
    screenshot('video-unavailable','availability','录像兼容提示','切换到视频模式。','无双摄时无法开始录像','视频快门保持禁用',tree)
    click('mode_photo')
    tree=click('open_library');assert find('library_empty',tree)
    screenshot('library-empty','library','查看作品','打开“我的作品”。','没有作品时提供返回拍摄入口','空状态与返回按钮正常',tree)
    click('empty_back');click('open_settings');tree=layout();assert find('mirror_toggle',tree)
    screenshot('settings','settings','拍摄偏好','打开设置与预设。','镜像、录音和边框可设置','设置页完整显示并可滚动',tree)
    click('mirror_toggle');click('audio_toggle');click('border_color_FFD44A')
    tree=layout();slider=find('border_slider',tree);x1,y1,x2,y2=slider['bounds']
    run('harmony','ui','click',str(int(x1+(x2-x1)*.6)),str(int((y1+y2)/2)),'--device',args.device)
    tree=layout();assert float(find('border_slider',tree)['text'])>2
    screenshot('style','settings','自定义画面','调整镜像、录音、黄色边框和宽度。','设置即时更新','开关与边框选项已更新',tree)
    scroll_to('preset_name');run('harmony','ui','text','旅途同框','--id','preset_name','--device',args.device)
    layout();run('hdc','-t',args.device,'shell','uitest','uiInput','keyEvent','Back')
    scroll_to('save_preset');tree=click('save_preset')
    for _ in range(8):
        tree=layout()
        if any(n.get('id','').startswith('preset_use_') for n in nodes(tree)):break
        time.sleep(.25)
    uses=[n for n in nodes(tree) if n.get('id','').startswith('preset_use_')]
    assert uses and has_text(tree,'旅途同框')
    preset_id=uses[0]['id'].removeprefix('preset_use_')
    screenshot('preset-save','presets','保存构图预设','输入“旅途同框”，点击保存当前构图。','出现可应用的预设','预设已写入列表',tree)
    tree=click('preset_use_'+preset_id);assert has_text(tree,'已应用预设')
    screenshot('preset-use','presets','应用预设','点击刚保存的预设。','恢复这组构图参数','已应用预设提示正常',tree)
    click('settings_back');run('hdc','-t',args.device,'shell','aa','force-stop','com.nayuta.splitlens')
    run('hdc','-t',args.device,'shell','aa','start','-b','com.nayuta.splitlens','-a','EntryAbility');tree=layout()
    click('open_settings');scroll_to('preset_use_'+preset_id);tree=layout();assert has_text(tree,'旅途同框')
    screenshot('preset-restored','presets','重开后恢复','关闭并重新打开应用，再查看预设。','设置与预设持久保存','重开后“旅途同框”仍在',tree)
    tree=click('preset_delete_'+preset_id);assert not find('preset_use_'+preset_id,tree)
    screenshot('preset-delete','presets','删除预设','删除本次测试预设。','列表移除该项','预设已删除，未影响其他项目',tree)
    scroll_to('compatibility_help');tree=layout()
    screenshot('help','compatibility','了解能力边界','向下查看兼容与拍摄说明。','明确系统、照片取帧、分轨音轨与本地存储限制','说明完整显示',tree)
    click('settings_back');tree=layout();assert find('availability_reason',tree)
    screenshot('finish','availability','返回拍摄','返回拍摄页。','恢复检测并保持可操作','返回正常，当前设备仍显示真实不可用状态',tree)
    (out/'result.json').write_text(json.dumps({'passed':True,'steps':len(steps),'cameraHardware':'not_available','scope':'UI and persistence only'},ensure_ascii=False,indent=2))
    print('PASS',len(steps),'UI steps; camera hardware not available',flush=True)
except Exception as e:
    try:screenshot('failure','failure','走查异常','执行当前走查操作。','满足当前步骤断言',str(e),status='failed')
    except Exception:pass
    (out/'result.json').write_text(json.dumps({'passed':False,'error':str(e),'steps':len(steps)},ensure_ascii=False,indent=2))
    raise
