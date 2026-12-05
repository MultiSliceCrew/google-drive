package google.drive.auth;

import haxe.crypto.Base64;
import haxe.crypto.Sha256;
import haxe.io.Bytes;

class Pkce
{
	static inline var CHARS:String = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~";

	public static function verifier(length:Int = 64):String
	{
		var buffer:StringBuf = new StringBuf();
		for (i in 0...length)
			buffer.add(CHARS.charAt(Std.random(CHARS.length)));
		return buffer.toString();
	}

	public static function challenge(verifier:String):String
	{
		return base64Url(Sha256.make(Bytes.ofString(verifier)));
	}

	public static function base64Url(bytes:Bytes):String
	{
		var text:String = Base64.encode(bytes, false);
		return StringTools.replace(StringTools.replace(text, "+", "-"), "/", "_");
	}
}
