package google.drive.net;

#if js
import haxe.io.Bytes;

class JsTransport implements Transport
{
	public function new() {}

	public function request(request:HttpRequest, onDone:HttpResponse->Void, ?onProgress:(loaded:Float, total:Float) -> Void):Void
	{
		var xhr = new js.html.XMLHttpRequest();
		xhr.open(request.method.toUpperCase(), request.url, true);
		xhr.responseType = ARRAYBUFFER;
		if (request.timeout != null) xhr.timeout = Std.int(request.timeout * 1000);
		if (request.headers != null)
			for (key => value in request.headers)
			{
				var lower:String = key.toLowerCase();
				if (lower != "content-length" && lower != "host" && lower != "user-agent") xhr.setRequestHeader(key, value);
			}
		if (onProgress != null) xhr.onprogress = event -> onProgress(event.loaded, event.lengthComputable ? event.total : -1);
		xhr.onload = _ ->
		{
			var headers:Map<String, String> = new Map();
			for (line in xhr.getAllResponseHeaders().split("\r\n"))
			{
				var colon:Int = line.indexOf(":");
				if (colon > 0) headers.set(StringTools.trim(line.substr(0, colon)).toLowerCase(), StringTools.trim(line.substr(colon + 1)));
			}
			var body:Bytes = xhr.response == null ? Bytes.alloc(0) : Bytes.ofData(xhr.response);
			onDone(new HttpResponse(xhr.status, headers, body));
		};
		xhr.onerror = _ -> onDone(new HttpResponse(0, null, null, "Network error"));
		xhr.ontimeout = _ -> onDone(new HttpResponse(0, null, null, "Timed out"));
		if (request.body != null) xhr.send(request.body.getData());
		else
			xhr.send();
	}
}
#end
