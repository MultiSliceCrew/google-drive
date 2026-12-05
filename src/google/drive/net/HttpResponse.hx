package google.drive.net;

import haxe.io.Bytes;

class HttpResponse
{
	public var status:Int;
	public var headers:Map<String, String>;
	public var body:Bytes;
	public var error:Null<String>;

	public function new(status:Int = 0, ?headers:Map<String, String>, ?body:Bytes, ?error:String)
	{
		this.status = status;
		this.headers = headers == null ? new Map() : headers;
		this.body = body == null ? Bytes.alloc(0) : body;
		this.error = error;
	}

	public var ok(get, never):Bool;

	function get_ok():Bool
	{
		return error == null && status >= 200 && status < 300;
	}

	public function header(name:String):Null<String>
	{
		return headers.get(name.toLowerCase());
	}

	public function text():String
	{
		return body == null ? "" : body.toString();
	}

	public function json():Dynamic
	{
		var content:String = text();
		if (content.length == 0) return null;
		return try haxe.Json.parse(content) catch (e:Dynamic) null;
	}
}
