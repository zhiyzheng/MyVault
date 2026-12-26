"""Only synthetic fixtures. Producer exits before any recovery process starts."""
import hashlib, os, pathlib, pty, select, shutil, subprocess, tempfile
from pathlib import Path
def run_tool(work, argv, p):
    master,slave=pty.openpty()
    env=dict(HOME=str(work),CFFIXED_USER_HOME=str(work),PATH='/usr/bin:/bin',LC_CTYPE='UTF-8',TMPDIR=str(work))
    try:
        with subprocess.Popen(['./mv-recover']+argv,cwd=str(work),env=env,stdin=slave,stdout=subprocess.PIPE,stderr=subprocess.PIPE) as child:
            if not select.select([child.stderr],[],[],10)[0]:
                child.kill()
                raise RuntimeError("no prompt")
            msg=os.read(child.stderr.fileno(),500)
            assert "主密码".encode() in msg, msg
            os.write(master,(p+'\n').encode())
            out,err=child.communicate(timeout=30)
            assert p.encode() not in out+err
            return child.returncode,out+err
    finally:
        os.close(master)
        os.close(slave)
def main():
    with tempfile.TemporaryDirectory(dir='/private/tmp',prefix='MVDisaster.') as lab:
        d=Path(lab)
        subprocess.run(['build/recoverytest',str(d)],check=True)
        assert not list(d.rglob('*.mvkey')) and not list(d.rglob('Local.json'))
        inputs=sorted((d/'only').glob('*.mv'))
        assert len(inputs)==17
        for f in inputs:
            name=f.stem
            src=Path('Tests/Fixtures' if name in ('v0.docx','v0.xlsx') else 'build/fixtures')/name
            with tempfile.TemporaryDirectory(dir='/private/tmp',prefix='MVEmptyHome.') as tmp:
                home=Path(tmp)
                shutil.copy2('mv-recover',home/'mv-recover')
                shutil.copy2(f,home/f.name)
                assert sorted(x.name for x in home.iterdir())==sorted(['mv-recover',f.name])
                if name=='test.md':
                    code,msg=run_tool(home,[f.name,name],'wrong-password')
                    assert code!=0 and not (home/name).exists()
                    print('PASS fresh process wrong password -> no output')
                code,msg=run_tool(home,[f.name,name],'示例-MV-test-360!_Only')
                assert code==0,msg
                out=(home/name).read_bytes()
                assert src.read_bytes()==out
                print('PASS password only',name,len(out),hashlib.sha256(out).hexdigest())
        print('PASS 17/17 independent CLI restores, byte identical. No backup or config.')
        shutil.copy2('mv-recover',d/'mv-recover')
        for s in ['sample.docx.mv','sample.mvkey']:
            shutil.copy2(Path('Tests/Fixtures')/s,d/s)
        code,msg=run_tool(d,['sample.mvkey','sample.docx.mv','bykey.docx'],'FixtureOnly-9284')
        assert code==0 and (d/'bykey.docx').read_bytes()==Path('Tests/Fixtures/v0.docx').read_bytes(),msg
        print('PASS legacy CLI backup mode')
if __name__=='__main__':main()
