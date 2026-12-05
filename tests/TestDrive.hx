package;

import google.drive.Drive;
import google.drive.DriveError;
import google.drive.Query;
import google.drive.auth.OAuth;
import google.drive.auth.Pkce;
import google.drive.auth.TokenStore;
import google.drive.net.HttpRequest;
import google.drive.net.HttpResponse;
import google.drive.net.MainThread;
import google.drive.net.Transport;
import google.drive.net.Url;
import haxe.io.Bytes;

class MockTransport implements Transport
{
	public var requests:Array<HttpRequest> = [];
	public var handler:HttpRequest->HttpResponse;

	public function new(handler:HttpRequest->HttpResponse)
	{
		this.handler = handler;
	}

	public function request(request:HttpRequest, onDone:HttpResponse->Void, ?onProgress:(Float, Float) -> Void):Void
	{
		requests.push(request);
		var response = handler(request);
		MainThread.run(() -> onDone(response));
	}
}

class TestDrive
{
	static var failed:Bool = false;

	static function check(condition:Bool, label:String):Void
	{
		if (!condition)
		{
			failed = true;
			Sys.println('FAIL $label');
		}
	}

	static function json(status:Int, data:Dynamic, ?headers:Map<String, String>):HttpResponse
	{
		return new HttpResponse(status, headers, Bytes.ofString(haxe.Json.stringify(data)));
	}

	static function pump(seconds:Float = 0.05):Void
	{
		var end = haxe.Timer.stamp() + seconds;
		while (haxe.Timer.stamp() < end)
		{
			MainThread.poll();
			Sys.sleep(0.005);
		}
		MainThread.poll();
	}

	static function main():Void
	{
		check(Pkce.challenge("dBjftJeZ4CVP-mJ92ZbmJmyRqTxxaPGyaN5U4fZAYkA") == "sP5TNuVQLaBCL53hbxXH7P8Hxjmn39JDl5m-z6KMXZo", "pkce");

		var q:String = Query.nameIs("it's").and(Query.inFolder("abc")).and(Query.folders().not());
		check(q == "((name = 'it\\'s') and ('abc' in parents)) and (not (mimeType = 'application/vnd.google-apps.folder'))", "query " + q);

		var parts = Url.parse("https://www.googleapis.com/drive/v3/files?x=1");
		check(parts.secure && parts.port == 443 && parts.host == "www.googleapis.com" && parts.path == "/drive/v3/files?x=1", "url");
		check(Url.withQuery("http://a/b", ["q" => "a b", "z" => "1"]) == "http://a/b?q=a%20b&z=1", "query string");
		check(Drive.formatTime(Date.fromTime(0)) == "1970-01-01T00:00:00Z", "format time " + Drive.formatTime(Date.fromTime(0)));

		OAuth.now = () -> 1000;
		var refreshCalls = 0;
		var listCalls = 0;
		var mock = new MockTransport(request ->
		{
			if (request.url.indexOf("oauth2.googleapis.com/token") >= 0)
			{
				var body = request.body.toString();
				if (body.indexOf("refresh_token") >= 0)
				{
					refreshCalls++;
					return json(200, {access_token: "new", expires_in: 3600});
				}
				if (body.indexOf("device_code") >= 0) return listCalls++ == 0 ? json(428, {error: "authorization_pending"}) : json(200, {access_token: "dev", refresh_token: "r2", expires_in: 3600});
			}
			if (request.url.indexOf("device/code") >= 0) return json(200, {device_code: "d", user_code: "ABCD-EFGH", verification_url: "https://google.com/device", expires_in: 600, interval: 0});
			if (request.url.indexOf("/files?") >= 0 && request.method == "GET")
			{
				if (request.headers.get("Authorization") == "Bearer old") return json(401, {error: {message: "expired"}});
				return json(200, {files: [{id: "1", name: "save.json", mimeType: "application/json"}]});
			}
			if (request.url.indexOf("uploadType=multipart") >= 0) return json(200, {id: "up", name: "x", mimeType: "text/plain"});
			if (request.url.indexOf("uploadType=resumable") >= 0) return new HttpResponse(200, ["location" => "https://upload/session"]);
			if (request.url == "https://upload/session")
			{
				var range = request.headers.get("Content-Range");
				return StringTools.endsWith(range, "-9/10") ? json(200, {id: "big", name: "big.bin", mimeType: "application/octet-stream"}) : new HttpResponse(308, ["range" => "bytes=0-" + range.split("-")[1].split("/")[0]]);
			}
			return json(404, {error: {message: "nope", errors: [{reason: "notFound"}]}});
		});

		var store = new MemoryTokenStore({accessToken: "old", refreshToken: "r", expiresAt: 5000});
		var auth = new OAuth("client", "secret", null, store, mock);
		var drive = new Drive(auth);
		var names:Array<String> = null;
		drive.list(Query.nameContains("save"), null, (result, error) -> names = result == null ? null : [for (f in result.files) f.name]);
		pump();
		check(names != null && names[0] == "save.json" && refreshCalls == 1 && auth.token.accessToken == "new", "refresh on 401 " + names);

		var uploaded = null;
		drive.uploadText("note.txt", "hello", {parents: ["folder"]}, (file, error) -> uploaded = file);
		pump();
		var last = mock.requests[mock.requests.length - 1];
		var body = last.body.toString();
		check(uploaded != null && uploaded.id == "up" && body.indexOf('"parents":["folder"]') > 0 && body.indexOf("hello") > 0 && last.headers.get("Content-Type").indexOf("multipart/related; boundary=") == 0, "multipart");

		drive.resumableThreshold = 4;
		drive.chunkSize = 4;
		var big = null;
		var progress:Float = 0;
		drive.upload("big.bin", Bytes.alloc(10), null, (file, error) -> big = file, (loaded, total) -> progress = loaded / total);
		pump(0.2);
		var chunks = [for (r in mock.requests) if (r.url == "https://upload/session") r.headers.get("Content-Range")];
		check(big != null && big.id == "big" && chunks.join(",") == "bytes 0-3/10,bytes 4-7/10,bytes 8-9/10" && progress == 1, "resumable " + chunks);

		var missing:DriveError = null;
		drive.delete("zzz", error -> missing = error);
		pump();
		check(missing != null && missing.status == 404 && missing.reason == "notFound", "error parse");

		var deviceAuth = new OAuth("client", "secret", null, null, mock);
		var shown:String = null;
		var signedIn = null;
		listCalls = 0;
		deviceAuth.signInWithDevice(code -> shown = code.userCode, (token, error) -> signedIn = token);
		pump(0.3);
		check(shown == "ABCD-EFGH" && signedIn != null && signedIn.accessToken == "dev" && deviceAuth.signedIn, "device flow");

		var signedOut = new OAuth("client", null, null, null, mock);
		var outError:DriveError = null;
		new Drive(signedOut).list(null, null, (_, error) -> outError = error);
		pump();
		check(outError != null && outError.reason == "notSignedIn", "not signed in");

		#if sys
		var path = "token_test.json";
		var fileStore = new FileTokenStore(path);
		fileStore.save({accessToken: "a", refreshToken: "b", expiresAt: 10});
		check(fileStore.load().refreshToken == "b", "file token store");
		fileStore.save(null);
		check(!sys.FileSystem.exists(path), "file token clear");
		#end

		Sys.println(failed ? "FAILED" : "ALL OK");
		if (failed) Sys.exit(1);
	}
}
