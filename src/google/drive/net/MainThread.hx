package google.drive.net;

class MainThread
{
	public static var autoPoll(default, null):Bool = false;

	#if (target.threaded)
	static var queue:sys.thread.Deque<Void->Void> = new sys.thread.Deque();
	#else
	static var queue:Array<Void->Void> = [];
	#end

	public static function run(work:Void->Void):Void
	{
		#if (target.threaded)
		queue.add(work);
		#else
		queue.push(work);
		#end
	}

	static var delayed:Array<{at:Float, work:Void->Void}> = [];

	public static function delay(seconds:Float, work:Void->Void):Void
	{
		run(() -> delayed.push({at: haxe.Timer.stamp() + seconds, work: work}));
	}

	public static function pending():Int
	{
		return delayed.length;
	}

	public static function poll():Int
	{
		var count:Int = 0;
		var now:Float = haxe.Timer.stamp();
		for (item in delayed.copy())
			if (item.at <= now)
			{
				delayed.remove(item);
				item.work();
				count++;
			}
		#if (target.threaded)
		var work:Null<Void->Void> = queue.pop(false);
		while (work != null)
		{
			work();
			count++;
			work = queue.pop(false);
		}
		#else
		while (queue.length > 0)
		{
			queue.shift()();
			count++;
		}
		#end
		return count;
	}

	public static function hook():Void
	{
		if (autoPoll) return;
		#if lime
		var app = lime.app.Application.current;
		if (app != null)
		{
			app.onUpdate.add(_ -> poll());
			autoPoll = true;
		}
		#end
	}
}
