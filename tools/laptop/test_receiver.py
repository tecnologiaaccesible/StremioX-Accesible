import io, json, tempfile, threading, unittest
from unittest.mock import patch
from pathlib import Path
import receiver as m

class Response(io.BytesIO):
    def getheader(self,k,d=None):
        return str(self.size) if k=="Content-Length" else d

class Test(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        m.ROOT=Path(tmp.name)
        m.jobs.clear()
        m.token="test"
        m.RESERVE=0

    def test_api(self):
        server=m.ThreadingHTTPServer(("127.0.0.1",0),m.Handler)
        threading.Thread(target=server.serve_forever,daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        def request(method,path,key="test",**params):
            c=m.http.HTTPConnection(*server.server_address)
            c.request(method,path,json.dumps(params),{"Authorization":"Bearer "+key})
            r=c.getresponse()
            result=r.status,json.loads(r.read())
            c.close()
            return result
        self.assertEqual(request("POST","/sx-save","wrong")[0],401)
        self.assertEqual(request("POST","/sx-save",url="file:///x",title="x")[0],400)
        with patch.object(m,"run") as worker:
            params=dict(url="https://example.org/a",title="X")
            code,res=request("POST","/sx-save",**params)
            self.assertEqual(code,202)
            self.assertEqual(request("POST","/sx-save",**params)[0],409)
            self.assertFalse(request("GET","/sx-save/"+res["id"])[1]["done"])
            worker.assert_called_once()

    def test_private(self):
        for addr in ["127.0.0.1","192.168.1.1","169.254.169.254","::1"]:
            with self.assertRaises(ValueError):
                m.Source(addr).connect()

    def test_copy(self):
        data=b"\x1aE\xdf\xa3matroska"+b"x"*2000000
        for content,size,reserve in [(data,len(data)+1,0),(b"<html>"*40,240,0),(data,len(data),10**20)]:
            m.RESERVE=reserve
            r=Response(content)
            r.size=size
            with self.assertRaises(ValueError):
                m.copy_video(r,"test","123",lambda _:None)
            self.assertFalse(list(m.ROOT.iterdir()))
        m.RESERVE=0
        r=Response(data)
        r.size=len(data)
        name=m.copy_video(r,"../../test","123",lambda _:None)
        self.assertEqual((m.ROOT/name).read_bytes(),data)
        self.assertEqual((m.ROOT/name).parent,m.ROOT)

if __name__=="__main__":
    unittest.main()
