package google.drive.auth;

typedef Token =
{
	var accessToken:String;
	@:optional var refreshToken:String;
	var expiresAt:Float;
	@:optional var scope:String;
	@:optional var tokenType:String;
}
