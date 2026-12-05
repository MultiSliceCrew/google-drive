package google.drive.net;

interface Transport
{
	public function request(request:HttpRequest, onDone:HttpResponse->Void, ?onProgress:(loaded:Float, total:Float) -> Void):Void;
}
