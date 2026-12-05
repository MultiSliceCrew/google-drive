package google.drive;

abstract Query(String) to String
{
	public static inline var FOLDER_MIME:String = "application/vnd.google-apps.folder";

	inline function new(text:String)
	{
		this = text;
	}

	@:from public static inline function fromString(text:String):Query
	{
		return new Query(text);
	}

	public static function quote(value:String):String
	{
		return "'" + StringTools.replace(StringTools.replace(value, "\\", "\\\\"), "'", "\\'") + "'";
	}

	public static function nameIs(name:String):Query
		return new Query('name = ${quote(name)}');

	public static function nameContains(text:String):Query
		return new Query('name contains ${quote(text)}');

	public static function fullText(text:String):Query
		return new Query('fullText contains ${quote(text)}');

	public static function mimeType(type:String):Query
		return new Query('mimeType = ${quote(type)}');

	public static function folders():Query
		return mimeType(FOLDER_MIME);

	public static function notFolders():Query
		return new Query('mimeType != ${quote(FOLDER_MIME)}');

	public static function inFolder(folderId:String):Query
		return new Query('${quote(folderId)} in parents');

	public static function notTrashed():Query
		return new Query("trashed = false");

	public static function modifiedAfter(date:Date):Query
		return new Query('modifiedTime > ${quote(Drive.formatTime(date))}');

	public static function appProperty(key:String, value:String):Query
		return new Query('appProperties has { key=${quote(key)} and value=${quote(value)} }');

	public static function all(parts:Array<Query>):Query
		return new Query([for (part in parts) if ((part : String).length > 0) '(${(part : String)})'].join(" and "));

	public static function any(parts:Array<Query>):Query
		return new Query([for (part in parts) if ((part : String).length > 0) '(${(part : String)})'].join(" or "));

	public function and(other:Query):Query
		return all([new Query(this), other]);

	public function or(other:Query):Query
		return any([new Query(this), other]);

	public function not():Query
		return new Query('not (${this})');
}
