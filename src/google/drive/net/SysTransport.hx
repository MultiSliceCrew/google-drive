package google.drive.net;

#if sys
import haxe.io.Bytes;
import haxe.io.BytesBuffer;
import haxe.io.Input;
import haxe.io.Output;

class SysTransport implements Transport
{
	public var userAgent:String = "haxe-google-drive/1.0";
	public var maxRedirects:Int = 5;
	public var defaultTimeout:Float = 60;
	public var threaded:Bool = #if target.threaded true #else false #end;

	public function new() {}

	public function request(request:HttpRequest, onDone:HttpResponse->Void, ?onProgress:(loaded:Float, total:Float) -> Void):Void
	{
		var progress = onProgress == null ? null : (loaded:Float, total:Float) -> MainThread.run(() -> onProgress(loaded, total));
		#if target.threaded
		if (threaded)
		{
			sys.thread.Thread.create(() ->
			{
				var response = perform(request, progress);
				MainThread.run(() -> onDone(response));
			});
			return;
		}
		#end
		var response = perform(request, progress);
		MainThread.run(() -> onDone(response));
	}

	public function perform(request:HttpRequest, ?onProgress:(loaded:Float, total:Float) -> Void):HttpResponse
	{
		var url:String = request.url;
		var method:String = request.method.toUpperCase();
		var body:Null<Bytes> = request.body;
		for (redirect in 0...maxRedirects + 1)
		{
			var response:HttpResponse = performOnce(method, url, request.headers, body, request.timeout == null ? defaultTimeout : request.timeout, request.saveTo,
				onProgress);
			var location:Null<String> = response.header("location");
			if (response.error == null && location != null && [301, 302, 303, 307, 308].indexOf(response.status) >= 0)
			{
				url = resolve(url, location);
				if (response.status == 303 || ((response.status == 301 || response.status == 302) && method == "POST"))
				{
					method = "GET";
					body = null;
				}
				continue;
			}
			return response;
		}
		return new HttpResponse(0, null, null, "Too many redirects");
	}

	function performOnce(method:String, url:String, headers:Null<Map<String, String>>, body:Null<Bytes>, timeout:Float, saveTo:Null<String>,
			onProgress:Null<(Float, Float) -> Void>):HttpResponse
	{
		var parts = Url.parse(url);
		if (parts == null) return new HttpResponse(0, null, null, 'Bad url $url');

		var socket:sys.net.Socket = null;
		var file:Null<sys.io.FileOutput> = null;
		try
		{
			#if (hxcpp || hl || neko_ssl || java || python || php || eval)
			socket = parts.secure ? new sys.ssl.Socket() : new sys.net.Socket();
			#else
			if (parts.secure) return new HttpResponse(0, null, null, "HTTPS is not supported on this target");
			socket = new sys.net.Socket();
			#end
			socket.setTimeout(timeout);
			socket.connect(new sys.net.Host(parts.host), parts.port);

			var head:StringBuf = new StringBuf();
			head.add('$method ${parts.path} HTTP/1.1\r\n');
			head.add('Host: ${parts.host}${(parts.secure && parts.port == 443) || (!parts.secure && parts.port == 80) ? "" : ":" + parts.port}\r\n');
			head.add('User-Agent: $userAgent\r\n');
			head.add("Connection: close\r\n");
			head.add("Accept-Encoding: identity\r\n");
			var hasLength:Bool = false;
			if (headers != null)
				for (key => value in headers)
				{
					if (key.toLowerCase() == "content-length") hasLength = true;
					head.add('$key: $value\r\n');
				}
			if (!hasLength && (body != null || method == "POST" || method == "PUT" || method == "PATCH"))
				head.add('Content-Length: ${body == null ? 0 : body.length}\r\n');
			head.add("\r\n");

			var output:Output = socket.output;
			output.writeString(head.toString());
			if (body != null && body.length > 0) output.writeFullBytes(body, 0, body.length);
			output.flush();

			var input:Input = socket.input;
			var statusLine:String = input.readLine();
			var statusParts:Array<String> = statusLine.split(" ");
			var status:Null<Int> = statusParts.length > 1 ? Std.parseInt(statusParts[1]) : null;
			if (status == null) throw 'Bad status line: $statusLine';

			var responseHeaders:Map<String, String> = new Map();
			while (true)
			{
				var line:String = input.readLine();
				if (line.length == 0) break;
				var colon:Int = line.indexOf(":");
				if (colon <= 0) continue;
				var key:String = StringTools.trim(line.substr(0, colon)).toLowerCase();
				var value:String = StringTools.trim(line.substr(colon + 1));
				responseHeaders.set(key, responseHeaders.exists(key) ? responseHeaders.get(key) + ", " + value : value);
			}

			var redirect:Bool = responseHeaders.exists("location") && status >= 300 && status < 400;
			var writeFile:Bool = saveTo != null && status >= 200 && status < 300 && !redirect;
			if (writeFile) file = sys.io.File.write(saveTo, true);

			var collected:BytesBuffer = new BytesBuffer();
			var loaded:Float = 0;
			var lengthHeader:Null<String> = responseHeaders.get("content-length");
			var total:Float = lengthHeader == null ? -1 : Std.parseFloat(lengthHeader);
			var sink = (chunk:Bytes, length:Int) ->
			{
				if (length <= 0) return;
				if (file != null) file.writeBytes(chunk, 0, length);
				else collected.addBytes(chunk, 0, length);
				loaded += length;
				if (onProgress != null) onProgress(loaded, total);
			};

			var buffer:Bytes = Bytes.alloc(65536);
			if (method == "HEAD" || status == 204 || status == 304) {}
			else if (StringTools.trim(responseHeaders.exists("transfer-encoding") ? responseHeaders.get("transfer-encoding") : "").toLowerCase() == "chunked")
			{
				while (true)
				{
					var sizeLine:String = StringTools.trim(input.readLine());
					var semicolon:Int = sizeLine.indexOf(";");
					if (semicolon >= 0) sizeLine = sizeLine.substr(0, semicolon);
					var size:Null<Int> = Std.parseInt("0x" + sizeLine);
					if (size == null || size <= 0) break;
					var remaining:Int = size;
					while (remaining > 0)
					{
						var count:Int = input.readBytes(buffer, 0, Std.int(Math.min(buffer.length, remaining)));
						if (count <= 0) break;
						sink(buffer, count);
						remaining -= count;
					}
					input.readLine();
				}
			}
			else if (total >= 0)
			{
				var remaining:Float = total;
				while (remaining > 0)
				{
					var count:Int = input.readBytes(buffer, 0, Std.int(Math.min(buffer.length, remaining)));
					if (count <= 0) break;
					sink(buffer, count);
					remaining -= count;
				}
			}
			else
			{
				try
				{
					while (true)
					{
						var count:Int = input.readBytes(buffer, 0, buffer.length);
						if (count <= 0) break;
						sink(buffer, count);
					}
				}
				catch (e:haxe.io.Eof) {}
			}

			if (file != null)
			{
				file.close();
				file = null;
			}
			socket.close();
			return new HttpResponse(status, responseHeaders, collected.getBytes());
		}
		catch (e:Dynamic)
		{
			if (file != null)
				try
					file.close()
				catch (_:Dynamic) {}
			if (socket != null)
				try
					socket.close()
				catch (_:Dynamic) {}
			return new HttpResponse(0, null, null, Std.string(e));
		}
	}

	static function resolve(base:String, location:String):String
	{
		if (location.indexOf("://") > 0) return location;
		var parts = Url.parse(base);
		if (parts == null) return location;
		var origin:String = (parts.secure ? "https://" : "http://") + parts.host + ":" + parts.port;
		if (StringTools.startsWith(location, "/")) return origin + location;
		var path:String = parts.path;
		var question:Int = path.indexOf("?");
		if (question >= 0) path = path.substr(0, question);
		return origin + path.substr(0, path.lastIndexOf("/") + 1) + location;
	}
}
#end
