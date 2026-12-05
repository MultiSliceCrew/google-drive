package google.drive.net;

import haxe.io.Bytes;

typedef HttpRequest =
{
	var method:String;
	var url:String;
	@:optional var headers:Map<String, String>;
	@:optional var body:Bytes;
	@:optional var timeout:Float;
	@:optional var saveTo:String;
}
