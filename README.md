# google-drive

Google Drive for Haxe games and apps. Works on hxcpp (Windows, macOS, Linux, Android, iOS), HashLink, Neko and JavaScript, with or without Lime.

- Sign in with a **device code** (the player opens google.com/device on any device and types a code, works on phones, consoles and TVs) or with the **browser** on desktop (loopback with PKCE)
- Tokens are refreshed on their own and can be kept in a file between sessions
- List and search files with a query builder, get, find by name and list every page
- Upload with multipart or resumable uploads in chunks with progress, update existing files, upload straight from a path
- Download to memory or straight to a file with progress, export Google Docs, download public files
- Folders (`ensureFolder("Game/Backups")` creates what is missing), rename, move, copy, trash, restore, delete, share links and storage info
- `save` and `load` by name, including the hidden **app data folder** for save sync that does not show up in the player's Drive
- Retries rate limits and server errors with backoff, and refreshes the token once on 401

## Install

```
haxelib git google-drive https://github.com/MultiSliceCrew/google-drive
```

```xml
<haxelib name="google-drive" />
```

## Google Cloud setup

1. Create a project in the Google Cloud console and enable the **Google Drive API**.
2. Configure the OAuth consent screen.
3. Create OAuth client IDs: **TVs and Limited Input devices** for the device code sign in, **Desktop app** for the browser sign in, or **Web application** for JavaScript.
4. Use the `drive.file` and `drive.appdata` scopes (the default). They only reach files made by your app, and the device code sign in only allows these.

## Usage

```haxe
import google.drive.Drive;
import google.drive.Query;
import google.drive.auth.OAuth;
import google.drive.auth.TokenStore;

var auth = new OAuth(CLIENT_ID, CLIENT_SECRET, null, new FileTokenStore("drive_token.json"));
var drive = new Drive(auth);

if (!auth.signedIn)
	auth.signInWithDevice(code -> showCode(code.userCode, code.verificationUrl), (token, error) -> trace(error == null ? "signed in" : error));

drive.save("save.json", haxe.io.Bytes.ofString(json), {appData: true}, (file, error) -> {});
drive.load("save.json", null, true, (bytes, error) -> {});

drive.ensureFolder("MyGame/Replays", (folderId, error) ->
	drive.uploadFile("replay.json", null, {parents: [folderId]}, (file, error) -> {}, (loaded, total) -> {}));

drive.list(Query.nameContains("replay").and(Query.notFolders()), {orderBy: "modifiedTime desc"}, (result, error) -> {});
```

Callbacks run on the main thread. With Lime this happens on its own, without Lime call `google.drive.net.MainThread.poll()` every frame.

On desktop `auth.signInWithBrowser((token, error) -> {})` opens the browser (set `auth.openUrl` when not using Lime).

## Tests

```
haxe -cp src -cp tests -main TestDrive --interp
```
