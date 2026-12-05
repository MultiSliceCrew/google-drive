package google.drive.auth;

import haxe.crypto.Base64;
import haxe.crypto.Sha256;
import haxe.io.Bytes;

class Pkce
{
	static inline var CHARS:String = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~";

	public static function verifier(length:Int = 64):String
	{
		var noise:Null<Bytes> = secureBytes(length);
		var buffer:StringBuf = new StringBuf();
		for (i in 0...length)
		{
			var value:Int = noise == null ? Std.random(256) : noise.get(i) ^ Std.random(256);
			buffer.add(CHARS.charAt(value % CHARS.length));
		}
		return buffer.toString();
	}

	static function secureBytes(length:Int):Null<Bytes>
	{
		#if js
		try
		{
			var array = new js.lib.Uint8Array(length);
			js.Lib.global.crypto.getRandomValues(array);
			return Bytes.ofData(array.buffer);
		}
		catch (e:Dynamic) {}
		#elseif sys
		try
		{
			if (sys.FileSystem.exists("/dev/urandom"))
			{
				var input = sys.io.File.read("/dev/urandom", true);
				var bytes:Bytes = input.read(length);
				input.close();
				return bytes;
			}
		}
		catch (e:Dynamic) {}
		#end
		return null;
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
