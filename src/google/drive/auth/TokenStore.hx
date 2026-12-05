package google.drive.auth;

interface TokenStore
{
	public function load():Null<Token>;
	public function save(token:Null<Token>):Void;
}

class MemoryTokenStore implements TokenStore
{
	var token:Null<Token> = null;

	public function new(?token:Token)
	{
		this.token = token;
	}

	public function load():Null<Token>
		return token;

	public function save(token:Null<Token>):Void
		this.token = token;
}

#if sys
class FileTokenStore implements TokenStore
{
	public var path(default, null):String;

	public function new(path:String)
	{
		this.path = path;
	}

	public function load():Null<Token>
	{
		try
		{
			if (!sys.FileSystem.exists(path)) return null;
			var data:Dynamic = haxe.Json.parse(sys.io.File.getContent(path));
			if (data == null || data.accessToken == null) return null;
			return {
				accessToken: data.accessToken,
				refreshToken: data.refreshToken,
				expiresAt: data.expiresAt == null ? 0 : data.expiresAt,
				scope: data.scope,
				tokenType: data.tokenType
			};
		}
		catch (e:Dynamic)
		{
			return null;
		}
	}

	public function save(token:Null<Token>):Void
	{
		try
		{
			if (token == null)
			{
				if (sys.FileSystem.exists(path)) sys.FileSystem.deleteFile(path);
				return;
			}
			var directory:String = haxe.io.Path.directory(path);
			if (directory.length > 0 && !sys.FileSystem.exists(directory)) sys.FileSystem.createDirectory(directory);
			sys.io.File.saveContent(path, haxe.Json.stringify(token));
		}
		catch (e:Dynamic) {}
	}
}
#end
