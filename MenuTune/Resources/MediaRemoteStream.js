// MediaRemoteStream.js
// MenuTune
//
// Long-running helper that streams system-wide Now Playing info as JSON lines.
//
// Run with: /usr/bin/osascript -l JavaScript MediaRemoteStream.js [safetyIntervalSeconds]
//
// MediaRemote is a private framework that only entitled processes may query, which
// `osascript` is. Spawning `osascript` for every poll is expensive (process launch +
// loading the framework each time), so this script stays alive, keeps the framework
// loaded and prints one line to stdout only when the state changes:
//
//   {"bundleID":"com.spotify.client","title":"…","artist":"…","album":"…",
//    "duration":256.2,"elapsed":12.5,"timestamp":1764397978.1,"rate":1}
//
// `elapsed` is the position at `timestamp` (seconds since 1970); consumers extrapolate
// the live position with `rate`. A line without `title` means nothing is playing.
//
// Changes are event-driven: the script registers for MediaRemote's now-playing
// notifications and re-reads the state shortly after one arrives. A check every
// `safetyIntervalSeconds` catches anything a notification missed; if registering fails,
// that check runs every second instead.
//
// The script exits as soon as its stdin reaches end-of-file: the app keeps the write end
// of a pipe open and never writes to it, so EOF means the app quit or died (the kernel
// closes the pipe even after a crash or SIGKILL). As a backup, the safety check also exits
// once the parent process is gone (the helper was reparented to launchd). Run by hand,
// keep stdin open (e.g. a terminal), or the script exits right away.

ObjC.import('Foundation');
// exit() and getppid() live in the C standard library, not Foundation.
ObjC.import('stdlib');

// Posted by MediaRemote (once registered) when the track, its metadata or position, the
// playing state, or the now-playing app changes. Each change posts several of these
// within a few milliseconds; they are coalesced into one check.
const NOTIFICATIONS = [
    'kMRMediaRemoteNowPlayingInfoDidChangeNotification',
    'kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification',
    'kMRMediaRemoteNowPlayingApplicationDidChangeNotification',
    'kMRMediaRemoteNowPlayingPlayerDidChange',
];

// Delay between the first notification of a burst and the check.
const COALESCE_DELAY = 0.1;
// Safety-net interval when notifications aren't available.
const FALLBACK_INTERVAL = 1;

let request = null;
let parentPID = 0;
let lastLine = null;
let checkScheduled = false;

ObjC.registerSubclass({
    name: 'MenuTuneNowPlayingObserver',
    methods: {
        // A MediaRemote notification arrived.
        'nowPlayingDidChange:': {
            types: ['void', ['id']],
            implementation: function (notification) {
                if (checkScheduled) {
                    return;
                }
                checkScheduled = true;
                observer.performSelectorWithObjectAfterDelay('scheduledCheck:', $(), COALESCE_DELAY);
            },
        },
        'scheduledCheck:': {
            types: ['void', ['id']],
            implementation: function (unused) {
                checkScheduled = false;
                check();
            },
        },
        // A background read of stdin finished; no data means end-of-file.
        'standardInputDidRead:': {
            types: ['void', ['id']],
            implementation: function (notification) {
                const info = notification.userInfo;
                const data = info && !info.isNil()
                    ? info.objectForKey('NSFileHandleNotificationDataItem') : null;
                // JXA returns NSData's length as a string.
                if (!data || data.isNil() || Number(data.length) === 0) {
                    $.exit(0);
                }
                // The app never writes; ignore unexpected input and keep watching.
                notification.object.readInBackgroundAndNotify;
            },
        },
        // Safety-net timer.
        'timerFired:': {
            types: ['void', ['id']],
            implementation: function (timer) {
                // Orphaned (parent crashed or was killed): reparented to launchd.
                if ($.getppid() !== parentPID) {
                    $.exit(0);
                }
                check();
            },
        },
    },
});

const observer = $.MenuTuneNowPlayingObserver.alloc.init;

function run(argv) {
    $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework').load;
    request = $.NSClassFromString('MRNowPlayingRequest');
    if (!request || request.isNil()) {
        writeLine(JSON.stringify({ error: 'MRNowPlayingRequest unavailable' }));
        $.exit(2);
    }

    ObjC.bindFunction('getppid', ['int', []]);
    parentPID = $.getppid();
    watchStandardInput();

    let interval = Math.max(0.25, parseFloat(argv[0]) || 5);
    if (!registerForNotifications()) {
        interval = Math.min(interval, FALLBACK_INTERVAL);
    }

    $.NSTimer.scheduledTimerWithTimeIntervalTargetSelectorUserInfoRepeats(
        interval, observer, 'timerFired:', $(), true);
    check();

    // The timer keeps the run loop alive; callbacks run between iterations.
    while (true) {
        $.NSRunLoop.mainRunLoop.runModeBeforeDate($.NSDefaultRunLoopMode, $.NSDate.distantFuture);
    }
}

/// Exits when stdin reaches end-of-file (see the header). The read runs in the
/// background and reports back on the main run loop, like the notifications.
function watchStandardInput() {
    const stdin = $.NSFileHandle.fileHandleWithStandardInput;
    $.NSNotificationCenter.defaultCenter.addObserverSelectorNameObject(
        observer, 'standardInputDidRead:', 'NSFileHandleReadCompletionNotification', stdin);
    stdin.readInBackgroundAndNotify;
}

/// Asks MediaRemote to post now-playing notifications on the main queue and observes them.
/// Returns false if that isn't possible on this system.
function registerForNotifications() {
    try {
        ObjC.bindFunction('MRMediaRemoteRegisterForNowPlayingNotifications', ['void', ['id']]);
        const mainQueue = $.NSOperationQueue.mainQueue.underlyingQueue;
        if (!mainQueue || mainQueue.isNil()) {
            return false;
        }
        $.MRMediaRemoteRegisterForNowPlayingNotifications(mainQueue);
    } catch (e) {
        return false;
    }
    const center = $.NSNotificationCenter.defaultCenter;
    for (const name of NOTIFICATIONS) {
        center.addObserverSelectorNameObject(observer, 'nowPlayingDidChange:', name, $());
    }
    return true;
}

function check() {
    let line = null;
    try {
        line = JSON.stringify(snapshot());
    } catch (e) {
        // Transient MediaRemote failure: skip this check.
    }
    if (line !== null && line !== lastLine) {
        writeLine(line);
        lastLine = line;
    }
}

function snapshot() {
    const result = {};

    const playerPath = request.localNowPlayingPlayerPath;
    if (playerPath && !playerPath.isNil()) {
        const client = playerPath.client;
        if (client && !client.isNil()) {
            result.bundleID = unwrapString(client.bundleIdentifier);
        }
    }

    const item = request.localNowPlayingItem;
    if (!item || item.isNil()) {
        return result;
    }
    const info = item.nowPlayingInfo;
    if (!info || info.isNil()) {
        return result;
    }

    const value = (key) => {
        const v = info.valueForKey('kMRMediaRemoteNowPlayingInfo' + key);
        return v && !v.isNil() ? v : null;
    };
    const string = (key) => {
        const v = value(key);
        return v ? unwrapString(v) : undefined;
    };
    const number = (key) => {
        const v = value(key);
        return v ? v.doubleValue : undefined;
    };

    result.title = string('Title');
    result.artist = string('Artist');
    result.album = string('Album');
    result.duration = number('Duration');
    result.elapsed = number('ElapsedTime');
    result.rate = number('PlaybackRate');

    const timestamp = value('Timestamp');
    if (timestamp) {
        result.timestamp = timestamp.timeIntervalSince1970;
    }
    return result;
}

function unwrapString(objcValue) {
    if (!objcValue || objcValue.isNil()) {
        return undefined;
    }
    const s = ObjC.unwrap(objcValue);
    return typeof s === 'string' ? s : undefined;
}

function writeLine(text) {
    const data = $(text + '\n').dataUsingEncoding($.NSUTF8StringEncoding);
    $.NSFileHandle.fileHandleWithStandardOutput.writeData(data);
}
