package google.drive.auth;

import google.drive.DriveError;
import google.drive.auth.TokenStore;
import google.drive.net.HttpRequest;
import google.drive.net.HttpResponse;
import google.drive.net.MainThread;
import google.drive.net.Transport;
import google.drive.net.Url;
import haxe.io.Bytes;

class OAuth
{
	public static inline var SCOPE_FILE:String = "https://www.googleapis.com/auth/drive.file";
	public static inline var SCOPE_APPDATA:String = "https://www.googleapis.com/auth/drive.appdata";
	public static inline var SCOPE_READONLY:String = "https://www.googleapis.com/auth/drive.readonly";
	public static inline var SCOPE_FULL:String = "https://www.googleapis.com/auth/drive";

	public static var authUrl:String = "https://accounts.google.com/o/oauth2/v2/auth";
	public static var tokenUrl:String = "https://oauth2.googleapis.com/token";
	public static var deviceUrl:String = "https://oauth2.googleapis.com/device/code";
	public static var revokeUrl:String = "https://oauth2.googleapis.com/revoke";

	public var clientId:String;
	public var clientSecret:Null<String>;
	public var scopes:Array<String>;
	public var store:TokenStore;
	public var transport:Transport;
	public var token(default, null):Null<Token>;
	public var refreshMargin:Float = 60;
	public var openUrl:Null<String->Void> = null;

	var refreshing:Bool = false;
	var waiting:Array<(Null<String>, Null<DriveError>) -> Void> = [];
	var deviceCancelled:Bool = false;

	public function new(clientId:String, ?clientSecret:String, ?scopes:Array<String>, ?store:TokenStore, ?transport:Transport)
	{
		this.clientId = clientId;
		this.clientSecret = clientSecret;
		this.scopes = scopes == null ? [SCOPE_FILE, SCOPE_APPDATA] : scopes;
		this.store = store == null ? new MemoryTokenStore() : store;
		this.transport = transport == null ? defaultTransport() : transport;
		this.token = this.store.load();
		MainThread.hook();
		#if lime
		if (openUrl == null) openUrl = url -> lime.system.System.openURL(url);
		#end
	}

	public static function defaultTransport():Transport
	{
		#if js
		return new google.drive.net.JsTransport();
		#elseif sys
		return new google.drive.net.SysTransport();
		#else
		throw "No HTTP transport for this target";
		#end
	}

	public var signedIn(get, never):Bool;

	function get_signedIn():Bool
	{
		return token != null && (token.refreshToken != null || !expired());
	}

	public function expired():Bool
	{
		return token == null || now() >= token.expiresAt - refreshMargin;
	}

	public function setToken(value:Null<Token>):Void
	{
		token = value;
		store.save(value);
	}

	public function signOut(revoke:Bool = true, ?done:Void->Void):Void
	{
		var current = token;
		setToken(null);
		if (!revoke || current == null)
		{
			if (done != null) done();
			return;
		}
		var value:String = current.refreshToken != null ? current.refreshToken : current.accessToken;
		post(Url.withQuery(revokeUrl, ["token" => value]), new Map(), _ -> if (done != null) done());
	}

	public function accessToken(callback:(Null<String>, Null<DriveError>) -> Void):Void
	{
		if (token == null)
		{
			callback(null, new DriveError(401, "Not signed in", "notSignedIn"));
			return;
		}
		if (!expired())
		{
			callback(token.accessToken, null);
			return;
		}
		if (token.refreshToken == null)
		{
			callback(null, new DriveError(401, "The session expired, sign in again", "expired"));
			return;
		}
		refresh(callback);
	}

	public function refresh(callback:(Null<String>, Null<DriveError>) -> Void):Void
	{
		waiting.push(callback);
		if (refreshing) return;
		refreshing = true;
		var refreshToken:String = token == null ? null : token.refreshToken;
		var params:Map<String, String> = [
			"client_id" => clientId,
			"grant_type" => "refresh_token",
			"refresh_token" => refreshToken
		];
		if (clientSecret != null) params.set("client_secret", clientSecret);
		post(tokenUrl, params, response ->
		{
			refreshing = false;
			var callbacks = waiting;
			waiting = [];
			if (!response.ok)
			{
				var error = DriveError.fromResponse(response);
				if (error.reason == "invalid_grant") setToken(null);
				for (cb in callbacks)
					cb(null, error);
				return;
			}
			var next = parseToken(response.json(), refreshToken);
			setToken(next);
			for (cb in callbacks)
				cb(next.accessToken, null);
		});
	}

	public function signInWithDevice(onCode:DeviceCode->Void, onDone:(Null<Token>, Null<DriveError>) -> Void):Void
	{
		deviceCancelled = false;
		post(deviceUrl, ["client_id" => clientId, "scope" => scopes.join(" ")], response ->
		{
			if (!response.ok)
			{
				onDone(null, DriveError.fromResponse(response));
				return;
			}
			var data:Dynamic = response.json();
			var code:DeviceCode = {
				userCode: data.user_code,
				verificationUrl: data.verification_url != null ? data.verification_url : data.verification_uri,
				expiresIn: data.expires_in == null ? 1800 : data.expires_in,
				interval: data.interval == null ? 5 : data.interval
			};
			onCode(code);
			pollDevice(data.device_code, code.interval, now() + code.expiresIn, onDone);
		});
	}

	public function cancelDeviceSignIn():Void
	{
		deviceCancelled = true;
	}

	function pollDevice(deviceCode:String, interval:Float, deadline:Float, onDone:(Null<Token>, Null<DriveError>) -> Void):Void
	{
		MainThread.delay(interval, () ->
		{
			if (deviceCancelled)
			{
				onDone(null, new DriveError(0, "Sign in cancelled", "cancelled"));
				return;
			}
			if (now() > deadline)
			{
				onDone(null, new DriveError(0, "The code expired", "expired_token"));
				return;
			}
			var params:Map<String, String> = [
				"client_id" => clientId,
				"device_code" => deviceCode,
				"grant_type" => "urn:ietf:params:oauth:grant-type:device_code"
			];
			if (clientSecret != null) params.set("client_secret", clientSecret);
			post(tokenUrl, params, response ->
			{
				if (response.ok)
				{
					var next = parseToken(response.json(), null);
					setToken(next);
					onDone(next, null);
					return;
				}
				var error = DriveError.fromResponse(response);
				switch (error.reason)
				{
					case "authorization_pending":
						pollDevice(deviceCode, interval, deadline, onDone);
					case "slow_down":
						pollDevice(deviceCode, interval + 5, deadline, onDone);
					default:
						onDone(null, error);
				}
			});
		});
	}

	public function authorizationUrl(redirectUri:String, state:String, challenge:String):String
	{
		return Url.withQuery(authUrl, [
			"client_id" => clientId,
			"redirect_uri" => redirectUri,
			"response_type" => "code",
			"scope" => scopes.join(" "),
			"state" => state,
			"code_challenge" => challenge,
			"code_challenge_method" => "S256",
			"access_type" => "offline",
			"prompt" => "consent"
		]);
	}

	public function exchangeCode(code:String, redirectUri:String, verifier:String, onDone:(Null<Token>, Null<DriveError>) -> Void):Void
	{
		var params:Map<String, String> = [
			"client_id" => clientId,
			"code" => code,
			"code_verifier" => verifier,
			"grant_type" => "authorization_code",
			"redirect_uri" => redirectUri
		];
		if (clientSecret != null) params.set("client_secret", clientSecret);
		post(tokenUrl, params, response ->
		{
			if (!response.ok)
			{
				onDone(null, DriveError.fromResponse(response));
				return;
			}
			var next = parseToken(response.json(), null);
			setToken(next);
			onDone(next, null);
		});
	}

	#if (sys && target.threaded)
	public function signInWithBrowser(onDone:(Null<Token>, Null<DriveError>) -> Void, port:Int = 0, ?page:String):Void
	{
		var verifier:String = Pkce.verifier();
		var state:String = Pkce.verifier(16);
		var server = new sys.net.Socket();
		try
		{
			server.bind(new sys.net.Host("127.0.0.1"), port);
			server.listen(1);
		}
		catch (e:Dynamic)
		{
			onDone(null, new DriveError(0, 'Could not open the sign in port: $e', "loopback"));
			return;
		}
		var redirectUri:String = 'http://127.0.0.1:${server.host().port}';
		var url:String = authorizationUrl(redirectUri, state, Pkce.challenge(verifier));
		if (openUrl != null) openUrl(url);
		var html:String = page == null ? "<html><body style='font-family:sans-serif'><h2>Signed in</h2>You can close this tab and go back to the game.</body></html>" : page;

		sys.thread.Thread.create(() ->
		{
			var result:{code:Null<String>, error:Null<String>} = {code: null, error: null};
			try
			{
				server.setTimeout(300);
				var client = server.accept();
				var line:String = client.input.readLine();
				var target:String = line.split(" ")[1];
				var question:Int = target.indexOf("?");
				var query:Map<String, String> = new Map();
				if (question >= 0)
					for (pair in target.substr(question + 1).split("&"))
					{
						var equals:Int = pair.indexOf("=");
						if (equals > 0) query.set(pair.substr(0, equals), StringTools.urlDecode(pair.substr(equals + 1)));
					}
				var body:Bytes = Bytes.ofString(html);
				client.output.writeString('HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: ${body.length}\r\nConnection: close\r\n\r\n');
				client.output.writeBytes(body, 0, body.length);
				client.close();
				if (query.get("state") != state) result.error = "The sign in reply did not match";
				else if (query.exists("error")) result.error = query.get("error");
				else
					result.code = query.get("code");
			}
			catch (e:Dynamic)
			{
				result.error = Std.string(e);
			}
			try
				server.close()
			catch (_:Dynamic) {}
			MainThread.run(() ->
			{
				if (result.code == null) onDone(null, new DriveError(0, result.error == null ? "No code" : result.error, "loopback"));
				else
					exchangeCode(result.code, redirectUri, verifier, onDone);
			});
		});
	}
	#end

	function post(url:String, params:Map<String, String>, onDone:HttpResponse->Void):Void
	{
		var request:HttpRequest = {
			method: "POST",
			url: url,
			headers: ["Content-Type" => "application/x-www-form-urlencoded"],
			body: Bytes.ofString(Url.query(params))
		};
		transport.request(request, onDone);
	}

	function parseToken(data:Dynamic, previousRefresh:Null<String>):Token
	{
		var expiresIn:Float = data == null || data.expires_in == null ? 3600 : data.expires_in;
		return {
			accessToken: data == null ? "" : data.access_token,
			refreshToken: data != null && data.refresh_token != null ? data.refresh_token : previousRefresh,
			expiresAt: now() + expiresIn,
			scope: data == null ? null : data.scope,
			tokenType: data == null ? null : data.token_type
		};
	}

	public static dynamic function now():Float
	{
		return Date.now().getTime() / 1000;
	}
}
