import json, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
class H(BaseHTTPRequestHandler):
    def log_message(self,*a): pass
    def out(self,status,obj,raw=False):
        data=(obj if raw else json.dumps(obj)).encode()
        self.send_response(status); self.send_header("content-length",str(len(data))); self.end_headers(); self.wfile.write(data)
    def do_GET(self):
        print("GET",self.path,flush=True)
        self.out(200,{"data":[{"id":"models/gemini-x"},{"id":"b10"},{"id":"b9"}]})
    def do_POST(self):
        kind=self.path.split("/")[1]; print("POST",self.path,flush=True); b=json.loads(self.rfile.read(int(self.headers["content-length"])))
        if kind=="lent": time.sleep(20)
        if kind=="refus": return self.out(401,{"error":{"message":"Incorrect API key"}})
        if kind=="html": return self.out(502,"<html>bad</html>",True)
        if kind in("sans-schema","sans-rien") and "response_format" in b: return self.out(400,{"error":"'response_format.type' must be 'text'"})
        if kind in("sans-effort","sans-rien") and "reasoning_effort" in b: return self.out(400,{"error":{"message":"Unrecognized request argument supplied: reasoning_effort"}})
        if kind=="sans-effort" and "response_format" not in b: return self.out(500,{"error":"schema perdu"})
        if kind=="sans-schema" and "reasoning_effort" not in b: return self.out(500,{"error":"effort perdu"})
        up={k:v.upper() for k,v in json.loads(b["messages"][1]["content"]).items()}
        t=json.dumps(up,ensure_ascii=False)
        if kind=="sans-rien": t="<think>{voyons}</think>Voici :\n```json\n"+t+"\n```"
        if kind=="vide": t=""
        if kind=="morceaux": t=[{"type":"thinking","thinking":[{"type":"text","text":"hum"}]},{"type":"text","text":t}]
        self.out(200,{"choices":[{"message":{"content":t}}]})
ThreadingHTTPServer(("127.0.0.1",9911),H).serve_forever()
