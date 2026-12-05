package google.drive;

import google.drive.net.HttpResponse;

class DriveError
{
	public var status:Int;
	public var message:String;
	public var reason:String;

	public function new(status:Int, message:String, reason:String = "")
	{
		this.status = status;
		this.message = message;
		this.reason = reason;
	}

	public static function fromResponse(response:HttpResponse):DriveError
	{
		if (response.error != null) return new DriveError(0, response.error, "network");
		var data:Dynamic = response.json();
		if (data != null && data.error != null)
		{
			if (Std.isOfType(data.error, String))
				return new DriveError(response.status, data.error_description != null ? data.error_description : data.error, data.error);
			var reason:String = "";
			var errors:Array<Dynamic> = data.error.errors;
			if (errors != null && errors.length > 0 && errors[0].reason != null) reason = errors[0].reason;
			return new DriveError(response.status, data.error.message != null ? data.error.message : 'HTTP ${response.status}', reason);
		}
		return new DriveError(response.status, 'HTTP ${response.status}', "");
	}

	public function toString():String
	{
		return 'DriveError($status${reason.length > 0 ? " " + reason : ""}: $message)';
	}
}
