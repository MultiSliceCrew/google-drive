package google.drive;

import google.drive.DriveFile;
import google.drive.auth.OAuth;
import google.drive.net.HttpRequest;
import google.drive.net.HttpResponse;
import google.drive.net.Transport;
import google.drive.net.Url;
import haxe.io.Bytes;
import haxe.io.BytesBuffer;

typedef UploadOptions =
{
	@:optional var mimeType:String;
	@:optional var parents:Array<String>;
	@:optional var description:String;
	@:optional var appProperties:Dynamic;
	@:optional var appData:Bool;
	@:optional var replaceId:String;
}

typedef ListOptions =
{
	@:optional var pageSize:Int;
	@:optional var pageToken:String;
	@:optional var orderBy:String;
	@:optional var fields:String;
	@:optional var appData:Bool;
	@:optional var includeTrashed:Bool;
}

typedef StorageInfo =
{
	var user:String;
	var email:String;
	var limit:Float;
	var usage:Float;
	var usageInDrive:Float;
}

class Drive
{
	public static var apiUrl:String = "https://www.googleapis.com/drive/v3";
	public static var uploadUrl:String = "https://www.googleapis.com/upload/drive/v3/files";
	public static inline var FILE_FIELDS:String = "id,name,mimeType,parents,size,modifiedTime,createdTime,md5Checksum,trashed,webViewLink,webContentLink,description,appProperties";

	public var auth(default, null):Null<OAuth>;
	public var transport:Transport;
	public var apiKey:Null<String>;
	public var resumableThreshold:Int = 5 * 1024 * 1024;
	public var chunkSize:Int = 8 * 1024 * 1024;
	public var maxRetries:Int = 3;

	public function new(?auth:OAuth, ?apiKey:String, ?transport:Transport)
	{
		this.auth = auth;
		this.apiKey = apiKey;
		this.transport = transport != null ? transport : (auth != null ? auth.transport : OAuth.defaultTransport());
		google.drive.net.MainThread.hook();
	}

	public static function formatTime(date:Date):String
	{
		var utc:Date = Date.fromTime(date.getTime() + date.getTimezoneOffset() * 60000);
		return DateTools.format(utc, "%Y-%m-%dT%H:%M:%S") + "Z";
	}

	public function list(?query:Query, ?options:ListOptions, callback:(Null<FileList>, Null<DriveError>) -> Void):Void
	{
		if (options == null) options = {};
		var params:Map<String, String> = [
			"pageSize" => Std.string(options.pageSize == null ? 100 : options.pageSize),
			"fields" => 'nextPageToken,files(${options.fields == null ? FILE_FIELDS : options.fields})'
		];
		var filters:Array<Query> = [];
		if (query != null && (query : String).length > 0) filters.push(query);
		if (options.includeTrashed != true) filters.push(Query.notTrashed());
		if (filters.length > 0) params.set("q", Query.all(filters));
		if (options.pageToken != null) params.set("pageToken", options.pageToken);
		if (options.orderBy != null) params.set("orderBy", options.orderBy);
		if (options.appData == true) params.set("spaces", "appDataFolder");
		json("GET", '$apiUrl/files', params, null, (data, error) ->
		{
			if (error != null)
			{
				callback(null, error);
				return;
			}
			var files:Array<DriveFile> = data.files == null ? [] : data.files;
			callback({files: files, nextPageToken: data.nextPageToken}, null);
		});
	}

	public function listAll(?query:Query, ?options:ListOptions, callback:(Null<Array<DriveFile>>, Null<DriveError>) -> Void, maxFiles:Int = 10000):Void
	{
		var all:Array<DriveFile> = [];
		var base:ListOptions = options == null ? {} : options;
		function page(token:Null<String>):Void
		{
			list(query, {
				pageSize: base.pageSize == null ? 1000 : base.pageSize,
				pageToken: token,
				orderBy: base.orderBy,
				fields: base.fields,
				appData: base.appData,
				includeTrashed: base.includeTrashed
			}, (result, error) ->
			{
				if (error != null)
				{
					callback(null, error);
					return;
				}
				for (file in result.files)
					all.push(file);
				if (result.nextPageToken != null && all.length < maxFiles) page(result.nextPageToken);
				else
					callback(all, null);
			});
		}
		page(null);
	}

	public function get(id:String, ?fields:String, callback:(Null<DriveFile>, Null<DriveError>) -> Void):Void
	{
		json("GET", '$apiUrl/files/${Url.encode(id)}', ["fields" => fields == null ? FILE_FIELDS : fields], null, callback);
	}

	public function find(name:String, ?parent:String, ?appData:Bool, callback:(Null<DriveFile>, Null<DriveError>) -> Void):Void
	{
		var query:Query = Query.nameIs(name);
		if (parent != null) query = query.and(Query.inFolder(parent));
		list(query, {pageSize: 1, appData: appData, orderBy: "modifiedTime desc"}, (result, error) ->
		{
			callback(error == null && result.files.length > 0 ? result.files[0] : null, error);
		});
	}

	public function download(id:String, callback:(Null<Bytes>, Null<DriveError>) -> Void, ?onProgress:(Float, Float) -> Void):Void
	{
		send("GET", '$apiUrl/files/${Url.encode(id)}', ["alt" => "media"], null, null, (response, error) -> callback(error == null ? response.body : null, error),
			onProgress);
	}

	#if sys
	public function downloadTo(id:String, path:String, callback:Null<DriveError>->Void, ?onProgress:(Float, Float) -> Void):Void
	{
		var directory:String = haxe.io.Path.directory(path);
		if (directory.length > 0 && !sys.FileSystem.exists(directory)) sys.FileSystem.createDirectory(directory);
		send("GET", '$apiUrl/files/${Url.encode(id)}', ["alt" => "media"], null, null, (_, error) -> callback(error), onProgress, path);
	}
	#end

	public function export(id:String, mimeType:String, callback:(Null<Bytes>, Null<DriveError>) -> Void):Void
	{
		send("GET", '$apiUrl/files/${Url.encode(id)}/export', ["mimeType" => mimeType], null, null, (response, error) -> callback(error == null ? response.body : null, error));
	}

	public function downloadPublic(id:String, callback:(Null<Bytes>, Null<DriveError>) -> Void, ?onProgress:(Float, Float) -> Void):Void
	{
		var url:String = Url.withQuery('https://drive.google.com/uc', ["export" => "download", "id" => id, "confirm" => "t"]);
		transport.request({method: "GET", url: url}, response -> callback(response.ok ? response.body : null, response.ok ? null : DriveError.fromResponse(response)),
			onProgress);
	}

	public function upload(name:String, data:Bytes, ?options:UploadOptions, callback:(Null<DriveFile>, Null<DriveError>) -> Void,
			?onProgress:(Float, Float) -> Void):Void
	{
		if (options == null) options = {};
		var metadata:Dynamic = buildMetadata(name, options);
		var mime:String = options.mimeType == null ? guessMime(name) : options.mimeType;
		if (data.length > resumableThreshold)
		{
			resumable(metadata, mime, data.length, (offset, length) -> data.sub(offset, length), options.replaceId, callback, onProgress);
			return;
		}
		var boundary:String = "drive" + Std.string(Std.random(0x7fffffff)) + Std.string(Std.random(0x7fffffff));
		var body:BytesBuffer = new BytesBuffer();
		body.addString('--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n');
		body.addString(haxe.Json.stringify(metadata));
		body.addString('\r\n--$boundary\r\nContent-Type: $mime\r\n\r\n');
		body.addBytes(data, 0, data.length);
		body.addString('\r\n--$boundary--\r\n');
		var method:String = options.replaceId == null ? "POST" : "PATCH";
		var url:String = options.replaceId == null ? uploadUrl : '$uploadUrl/${Url.encode(options.replaceId)}';
		send(method, url, ["uploadType" => "multipart", "fields" => FILE_FIELDS], ["Content-Type" => 'multipart/related; boundary=$boundary'], body.getBytes(),
			(response, error) -> callback(error == null ? response.json() : null, error), onProgress);
	}

	public function uploadText(name:String, text:String, ?options:UploadOptions, callback:(Null<DriveFile>, Null<DriveError>) -> Void):Void
	{
		upload(name, Bytes.ofString(text), options, callback);
	}

	#if sys
	public function uploadFile(path:String, ?name:String, ?options:UploadOptions, callback:(Null<DriveFile>, Null<DriveError>) -> Void,
			?onProgress:(Float, Float) -> Void):Void
	{
		if (!sys.FileSystem.exists(path))
		{
			callback(null, new DriveError(0, 'No file at $path', "notFound"));
			return;
		}
		if (options == null) options = {};
		var fileName:String = name == null ? haxe.io.Path.withoutDirectory(path) : name;
		var size:Int = Std.int(sys.FileSystem.stat(path).size);
		if (size <= resumableThreshold)
		{
			upload(fileName, sys.io.File.getBytes(path), options, callback, onProgress);
			return;
		}
		var mime:String = options.mimeType == null ? guessMime(fileName) : options.mimeType;
		resumable(buildMetadata(fileName, options), mime, size, (offset, length) ->
		{
			var input = sys.io.File.read(path, true);
			input.seek(offset, SeekBegin);
			var chunk:Bytes = input.read(length);
			input.close();
			return chunk;
		}, options.replaceId, callback, onProgress);
	}
	#end

	public function save(name:String, data:Bytes, ?options:UploadOptions, callback:(Null<DriveFile>, Null<DriveError>) -> Void):Void
	{
		if (options == null) options = {};
		var parent:Null<String> = options.parents != null && options.parents.length > 0 ? options.parents[0] : (options.appData == true ? "appDataFolder" : null);
		find(name, parent, options.appData, (existing, error) ->
		{
			if (error != null)
			{
				callback(null, error);
				return;
			}
			var next:UploadOptions = {
				mimeType: options.mimeType,
				description: options.description,
				appProperties: options.appProperties,
				appData: options.appData,
				parents: options.parents,
				replaceId: existing == null ? null : existing.id
			};
			upload(name, data, next, callback);
		});
	}

	public function load(name:String, ?parent:String, ?appData:Bool, callback:(Null<Bytes>, Null<DriveError>) -> Void):Void
	{
		find(name, parent, appData, (file, error) ->
		{
			if (error != null || file == null)
			{
				callback(null, error == null ? new DriveError(404, 'No file named $name', "notFound") : error);
				return;
			}
			download(file.id, callback);
		});
	}

	public function createFolder(name:String, ?parent:String, callback:(Null<DriveFile>, Null<DriveError>) -> Void):Void
	{
		var metadata:Dynamic = {name: name, mimeType: Query.FOLDER_MIME};
		if (parent != null) metadata.parents = [parent];
		json("POST", '$apiUrl/files', ["fields" => FILE_FIELDS], metadata, callback);
	}

	public function ensureFolder(path:String, callback:(Null<String>, Null<DriveError>) -> Void, ?root:String):Void
	{
		var names:Array<String> = [for (part in path.split("/")) if (StringTools.trim(part).length > 0) StringTools.trim(part)];
		function step(index:Int, parent:String):Void
		{
			if (index >= names.length)
			{
				callback(parent, null);
				return;
			}
			list(Query.nameIs(names[index]).and(Query.folders()).and(Query.inFolder(parent)), {pageSize: 1}, (result, error) ->
			{
				if (error != null)
				{
					callback(null, error);
					return;
				}
				if (result.files.length > 0) step(index + 1, result.files[0].id);
				else
					createFolder(names[index], parent, (folder, createError) ->
					{
						if (createError != null) callback(null, createError);
						else
							step(index + 1, folder.id);
					});
			});
		}
		step(0, root == null ? "root" : root);
	}

	public function update(id:String, metadata:Dynamic, callback:(Null<DriveFile>, Null<DriveError>) -> Void):Void
	{
		json("PATCH", '$apiUrl/files/${Url.encode(id)}', ["fields" => FILE_FIELDS], metadata, callback);
	}

	public function rename(id:String, name:String, callback:(Null<DriveFile>, Null<DriveError>) -> Void):Void
	{
		update(id, {name: name}, callback);
	}

	public function move(id:String, newParent:String, callback:(Null<DriveFile>, Null<DriveError>) -> Void):Void
	{
		get(id, "parents", (file, error) ->
		{
			if (error != null)
			{
				callback(null, error);
				return;
			}
			var params:Map<String, String> = ["addParents" => newParent, "fields" => FILE_FIELDS];
			if (file.parents != null && file.parents.length > 0) params.set("removeParents", file.parents.join(","));
			json("PATCH", '$apiUrl/files/${Url.encode(id)}', params, {}, callback);
		});
	}

	public function copy(id:String, ?name:String, ?parent:String, callback:(Null<DriveFile>, Null<DriveError>) -> Void):Void
	{
		var metadata:Dynamic = {};
		if (name != null) metadata.name = name;
		if (parent != null) metadata.parents = [parent];
		json("POST", '$apiUrl/files/${Url.encode(id)}/copy', ["fields" => FILE_FIELDS], metadata, callback);
	}

	public function trash(id:String, callback:(Null<DriveFile>, Null<DriveError>) -> Void):Void
	{
		update(id, {trashed: true}, callback);
	}

	public function restore(id:String, callback:(Null<DriveFile>, Null<DriveError>) -> Void):Void
	{
		update(id, {trashed: false}, callback);
	}

	public function delete(id:String, callback:Null<DriveError>->Void):Void
	{
		send("DELETE", '$apiUrl/files/${Url.encode(id)}', null, null, null, (_, error) -> callback(error));
	}

	public function share(id:String, role:String = "reader", type:String = "anyone", ?email:String, callback:(Null<String>, Null<DriveError>) -> Void):Void
	{
		var permission:Dynamic = {role: role, type: type};
		if (email != null) permission.emailAddress = email;
		json("POST", '$apiUrl/files/${Url.encode(id)}/permissions', null, permission, (_, error) ->
		{
			if (error != null)
			{
				callback(null, error);
				return;
			}
			get(id, "webViewLink,webContentLink", (file, getError) -> callback(getError == null ? (file.webContentLink != null ? file.webContentLink : file.webViewLink) : null, getError));
		});
	}

	public function about(callback:(Null<StorageInfo>, Null<DriveError>) -> Void):Void
	{
		json("GET", '$apiUrl/about', ["fields" => "user(displayName,emailAddress),storageQuota"], null, (data, error) ->
		{
			if (error != null)
			{
				callback(null, error);
				return;
			}
			var quota:Dynamic = data.storageQuota == null ? {} : data.storageQuota;
			callback({
				user: data.user == null ? "" : data.user.displayName,
				email: data.user == null ? "" : data.user.emailAddress,
				limit: quota.limit == null ? -1 : Std.parseFloat(quota.limit),
				usage: quota.usage == null ? 0 : Std.parseFloat(quota.usage),
				usageInDrive: quota.usageInDrive == null ? 0 : Std.parseFloat(quota.usageInDrive)
			}, null);
		});
	}

	public function json(method:String, url:String, ?params:Map<String, String>, ?body:Dynamic, callback:(Dynamic, Null<DriveError>) -> Void):Void
	{
		var headers:Map<String, String> = body == null ? null : ["Content-Type" => "application/json; charset=UTF-8"];
		send(method, url, params, headers, body == null ? null : Bytes.ofString(haxe.Json.stringify(body)), (response, error) -> callback(error == null ? response.json() : null, error));
	}

	public function send(method:String, url:String, ?params:Map<String, String>, ?headers:Map<String, String>, ?body:Bytes,
			callback:(Null<HttpResponse>, Null<DriveError>) -> Void, ?onProgress:(Float, Float) -> Void, ?saveTo:String):Void
	{
		var fullParams:Map<String, String> = params == null ? new Map() : params.copy();
		if (apiKey != null && auth == null) fullParams.set("key", apiKey);
		var fullUrl:String = Url.withQuery(url, fullParams);
		attempt(method, fullUrl, headers, body, callback, onProgress, saveTo, 0, false);
	}

	function attempt(method:String, url:String, headers:Null<Map<String, String>>, body:Null<Bytes>, callback:(Null<HttpResponse>, Null<DriveError>) -> Void,
			onProgress:Null<(Float, Float) -> Void>, saveTo:Null<String>, tries:Int, refreshed:Bool):Void
	{
		withAuth(headers, (fullHeaders, authError) ->
		{
			if (authError != null)
			{
				callback(null, authError);
				return;
			}
			var request:HttpRequest = {
				method: method,
				url: url,
				headers: fullHeaders,
				body: body,
				saveTo: saveTo
			};
			transport.request(request, response ->
			{
				if (response.ok)
				{
					callback(response, null);
					return;
				}
				if (response.status == 401 && auth != null && !refreshed && auth.token != null && auth.token.refreshToken != null)
				{
					auth.refresh((_, refreshError) ->
					{
						if (refreshError != null) callback(null, refreshError);
						else
							attempt(method, url, headers, body, callback, onProgress, saveTo, tries, true);
					});
					return;
				}
				if (shouldRetry(response) && tries < maxRetries)
				{
					google.drive.net.MainThread.delay(Math.pow(2, tries) + Math.random(), () -> attempt(method, url, headers, body, callback, onProgress, saveTo, tries + 1, refreshed));
					return;
				}
				callback(null, DriveError.fromResponse(response));
			}, onProgress);
		});
	}

	function withAuth(headers:Null<Map<String, String>>, callback:(Map<String, String>, Null<DriveError>) -> Void):Void
	{
		var result:Map<String, String> = headers == null ? new Map() : headers.copy();
		if (auth == null)
		{
			callback(result, null);
			return;
		}
		auth.accessToken((token, error) ->
		{
			if (token != null) result.set("Authorization", 'Bearer $token');
			callback(result, error);
		});
	}

	static function shouldRetry(response:HttpResponse):Bool
	{
		if (response.error != null) return true;
		if (response.status == 429 || response.status >= 500) return true;
		if (response.status == 403)
		{
			var reason:String = DriveError.fromResponse(response).reason;
			return reason == "rateLimitExceeded" || reason == "userRateLimitExceeded";
		}
		return false;
	}

	function resumable(metadata:Dynamic, mime:String, size:Int, read:(Int, Int) -> Bytes, replaceId:Null<String>, callback:(Null<DriveFile>, Null<DriveError>) -> Void,
			onProgress:Null<(Float, Float) -> Void>):Void
	{
		var method:String = replaceId == null ? "POST" : "PATCH";
		var url:String = replaceId == null ? uploadUrl : '$uploadUrl/${Url.encode(replaceId)}';
		send(method, url, ["uploadType" => "resumable", "fields" => FILE_FIELDS], [
			"Content-Type" => "application/json; charset=UTF-8",
			"X-Upload-Content-Type" => mime,
			"X-Upload-Content-Length" => Std.string(size)
		], Bytes.ofString(haxe.Json.stringify(metadata)), (response, error) ->
		{
			if (error != null)
			{
				callback(null, error);
				return;
			}
			var session:Null<String> = response.header("location");
			if (session == null)
			{
				callback(null, new DriveError(0, "No upload session", "upload"));
				return;
			}
			sendChunk(session, mime, size, 0, read, callback, onProgress, 0);
		});
	}

	function sendChunk(session:String, mime:String, size:Int, offset:Int, read:(Int, Int) -> Bytes, callback:(Null<DriveFile>, Null<DriveError>) -> Void,
			onProgress:Null<(Float, Float) -> Void>, tries:Int):Void
	{
		var length:Int = Std.int(Math.min(chunkSize, size - offset));
		var chunk:Bytes = read(offset, length);
		var headers:Map<String, String> = [
			"Content-Type" => mime,
			"Content-Range" => 'bytes $offset-${offset + length - 1}/$size'
		];
		transport.request({method: "PUT", url: session, headers: headers, body: chunk}, response ->
		{
			if (response.status == 200 || response.status == 201)
			{
				if (onProgress != null) onProgress(size, size);
				callback(response.json(), null);
				return;
			}
			if (response.status == 308)
			{
				var range:Null<String> = response.header("range");
				var next:Int = offset + length;
				if (range != null)
				{
					var dash:Int = range.lastIndexOf("-");
					var end:Null<Int> = dash >= 0 ? Std.parseInt(range.substr(dash + 1)) : null;
					if (end != null) next = end + 1;
				}
				if (onProgress != null) onProgress(next, size);
				sendChunk(session, mime, size, next, read, callback, onProgress, 0);
				return;
			}
			if (shouldRetry(response) && tries < maxRetries)
			{
				google.drive.net.MainThread.delay(Math.pow(2, tries) + Math.random(), () -> sendChunk(session, mime, size, offset, read, callback, onProgress, tries + 1));
				return;
			}
			callback(null, DriveError.fromResponse(response));
		}, onProgress == null ? null : (loaded, _) -> onProgress(offset + loaded, size));
	}

	static function buildMetadata(name:String, options:UploadOptions):Dynamic
	{
		var metadata:Dynamic = {name: name};
		if (options.replaceId == null)
		{
			if (options.parents != null) metadata.parents = options.parents;
			else if (options.appData == true) metadata.parents = ["appDataFolder"];
		}
		if (options.description != null) metadata.description = options.description;
		if (options.appProperties != null) metadata.appProperties = options.appProperties;
		if (options.mimeType != null && options.mimeType == Query.FOLDER_MIME) metadata.mimeType = options.mimeType;
		return metadata;
	}

	public static function guessMime(name:String):String
	{
		return switch (haxe.io.Path.extension(name).toLowerCase())
		{
			case "json": "application/json";
			case "txt" | "log": "text/plain";
			case "zip" | "fnfc": "application/zip";
			case "png": "image/png";
			case "jpg" | "jpeg": "image/jpeg";
			case "ogg": "audio/ogg";
			case "mp3": "audio/mpeg";
			case "wav": "audio/wav";
			case "mp4": "video/mp4";
			case "xml": "application/xml";
			default: "application/octet-stream";
		}
	}
}
