package google.drive.net;

typedef UrlParts =
{
	var secure:Bool;
	var host:String;
	var port:Int;
	var path:String;
}

class Url
{
	public static function parse(url:String):Null<UrlParts>
	{
		var pattern = ~/^(https?):\/\/([^\/:?#]+)(?::(\d+))?([^#]*)/i;
		if (!pattern.match(url)) return null;
		var secure:Bool = pattern.matched(1).toLowerCase() == "https";
		var port:Null<Int> = pattern.matched(3) == null ? null : Std.parseInt(pattern.matched(3));
		var path:String = pattern.matched(4);
		if (path == null || path.length == 0) path = "/";
		if (!StringTools.startsWith(path, "/")) path = "/" + path;
		return {
			secure: secure,
			host: pattern.matched(2),
			port: port == null ? (secure ? 443 : 80) : port,
			path: path
		};
	}

	public static function encode(value:String):String
	{
		return StringTools.urlEncode(value);
	}

	public static function query(params:Map<String, String>):String
	{
		var parts:Array<String> = [];
		var keys:Array<String> = [for (key in params.keys()) key];
		keys.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
		for (key in keys)
		{
			var value:Null<String> = params.get(key);
			if (value != null) parts.push(encode(key) + "=" + encode(value));
		}
		return parts.join("&");
	}

	public static function withQuery(base:String, params:Map<String, String>):String
	{
		var text:String = query(params);
		if (text.length == 0) return base;
		return base + (base.indexOf("?") >= 0 ? "&" : "?") + text;
	}
}
