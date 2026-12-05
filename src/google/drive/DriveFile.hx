package google.drive;

typedef DriveFile =
{
	var id:String;
	var name:String;
	var mimeType:String;
	@:optional var parents:Array<String>;
	@:optional var size:String;
	@:optional var modifiedTime:String;
	@:optional var createdTime:String;
	@:optional var md5Checksum:String;
	@:optional var trashed:Bool;
	@:optional var webViewLink:String;
	@:optional var webContentLink:String;
	@:optional var description:String;
	@:optional var appProperties:Dynamic;
}

typedef FileList =
{
	var files:Array<DriveFile>;
	@:optional var nextPageToken:String;
}
