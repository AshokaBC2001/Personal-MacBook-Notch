// Now Playing helper.
//
// Since macOS 15.4 only Apple-signed processes may read the system Now Playing
// info. This library is loaded into /usr/bin/perl (an Apple-signed host), so
// it can. It streams one JSON line per change to stdout and accepts commands
// on stdin. It is fully event-driven: idle unless playback actually changes,
// and it exits as soon as the app closes its stdin.

#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <unistd.h>

typedef void (*GetInfoFn)(dispatch_queue_t, void (^)(NSDictionary *));
typedef void (*GetIsPlayingFn)(dispatch_queue_t, void (^)(BOOL));
typedef void (*GetClientFn)(dispatch_queue_t, void (^)(id));
typedef NSString *(*ClientStringFn)(id);
typedef void (*RegisterFn)(dispatch_queue_t);
typedef Boolean (*SendCommandFn)(int, NSDictionary *);
typedef void (*SetElapsedFn)(double);

typedef id (*GetLocalOriginFn)(void);
typedef void (*GetCommandsFn)(id, dispatch_queue_t, void (^)(NSArray *));
typedef int (*CommandNumberFn)(id);
typedef Boolean (*CommandEnabledFn)(id);
typedef id (*CopyCommandValueFn)(id, NSString *) NS_RETURNS_RETAINED;

enum { kTogglePlayPause = 2, kNextTrack = 4, kPreviousTrack = 5, kSetRepeatMode = 25, kSetShuffleMode = 26 };

static GetInfoFn getInfo;
static GetIsPlayingFn getIsPlaying;
static GetClientFn getClient;
static ClientStringFn clientBundleID;
static ClientStringFn clientParentBundleID;
static SendCommandFn sendCommand;
static SetElapsedFn setElapsed;
static GetLocalOriginFn getLocalOrigin;
static GetCommandsFn getCommands;
static CommandNumberFn commandNumber;
static CommandEnabledFn commandEnabled;
static CopyCommandValueFn copyCommandValue;

static NSString *lastTrackKey;
static NSData *sentArtwork;
static BOOL emitScheduled;
static BOOL modesScheduled;
static NSMutableData *inputBuffer;

static NSString *asString(id v) { return [v isKindOfClass:NSString.class] ? v : nil; }
static NSNumber *asNumber(id v) { return [v isKindOfClass:NSNumber.class] ? v : nil; }

static void writeLine(NSDictionary *object) {
    NSData *json = [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
    if (!json) return;
    fwrite(json.bytes, 1, json.length, stdout);
    fputc('\n', stdout);
    fflush(stdout);
}

static void emitNow(void) {
    dispatch_queue_t q = dispatch_get_main_queue();
    getInfo(q, ^(NSDictionary *info) {
        getIsPlaying(q, ^(BOOL playing) {
            void (^finish)(NSString *) = ^(NSString *bundle) {
                NSMutableDictionary *out = [NSMutableDictionary dictionary];
                out[@"playing"] = @(playing);
                if (bundle.length) out[@"bundle"] = bundle;

                NSString *title = asString(info[@"kMRMediaRemoteNowPlayingInfoTitle"]);
                NSString *artist = asString(info[@"kMRMediaRemoteNowPlayingInfoArtist"]);
                NSString *album = asString(info[@"kMRMediaRemoteNowPlayingInfoAlbum"]);
                if (title) out[@"title"] = title;
                if (artist) out[@"artist"] = artist;
                if (album) out[@"album"] = album;

                NSNumber *duration = asNumber(info[@"kMRMediaRemoteNowPlayingInfoDuration"]);
                NSNumber *elapsed = asNumber(info[@"kMRMediaRemoteNowPlayingInfoElapsedTime"]);
                NSNumber *rate = asNumber(info[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"]);
                if (duration) out[@"duration"] = duration;
                if (elapsed) out[@"elapsed"] = elapsed;
                if (rate) out[@"rate"] = rate;
                id timestamp = info[@"kMRMediaRemoteNowPlayingInfoTimestamp"];
                if ([timestamp isKindOfClass:NSDate.class]) {
                    out[@"timestamp"] = @([(NSDate *)timestamp timeIntervalSince1970]);
                }

                // Artwork is sent once per track, and again if it changes: players
                // often report a new title first and its artwork a moment later.
                NSString *key = [NSString stringWithFormat:@"%@\x1f%@\x1f%@", title ?: @"", artist ?: @"", album ?: @""];
                if (![key isEqualToString:lastTrackKey]) {
                    lastTrackKey = key;
                    sentArtwork = nil;
                }
                out[@"trackKey"] = key;
                NSData *art = info[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
                if ([art isKindOfClass:NSData.class] && art.length > 0 && ![art isEqualToData:sentArtwork]) {
                    out[@"artwork"] = [art base64EncodedStringWithOptions:0];
                    sentArtwork = art;
                }
                writeLine(out);
            };

            if (getClient && clientBundleID) {
                getClient(q, ^(id client) {
                    NSString *bundle = nil;
                    if (client) {
                        // Browsers play through helper processes; prefer the parent app.
                        if (clientParentBundleID) bundle = clientParentBundleID(client);
                        if (!bundle.length) bundle = clientBundleID(client);
                    }
                    finish(bundle);
                });
            } else {
                finish(nil);
            }
        });
    });
}

// Shuffle and repeat, on a line of their own. A mode is left out when the
// player doesn't let other apps change it (most websites).
static void emitModes(void) {
    if (!getLocalOrigin || !getCommands || !commandNumber || !commandEnabled || !copyCommandValue) return;
    getCommands(getLocalOrigin(), dispatch_get_main_queue(), ^(NSArray *commands) {
        NSMutableDictionary *out = [NSMutableDictionary dictionaryWithObject:@YES forKey:@"modes"];
        for (id command in commands) {
            if (!commandEnabled(command)) continue;
            int number = commandNumber(command);
            if (number == kSetShuffleMode) {
                NSNumber *mode = asNumber(copyCommandValue(command, @"kMRMediaRemoteCommandInfoShuffleMode"));
                out[@"shuffle"] = mode ?: @1;
            } else if (number == kSetRepeatMode) {
                NSNumber *mode = asNumber(copyCommandValue(command, @"kMRMediaRemoteCommandInfoRepeatMode"));
                out[@"repeat"] = mode ?: @1;
            }
        }
        writeLine(out);
    });
}

static void scheduleModes(double delay) {
    if (modesScheduled) return;
    modesScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        modesScheduled = NO;
        emitModes();
    });
}

static void scheduleEmit(double delay) {
    if (emitScheduled) return;
    emitScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        emitScheduled = NO;
        emitNow();
    });
}

static void handleCommand(NSString *line) {
    if ([line isEqualToString:@"toggle"]) {
        sendCommand(kTogglePlayPause, nil);
    } else if ([line isEqualToString:@"next"]) {
        sendCommand(kNextTrack, nil);
    } else if ([line isEqualToString:@"prev"]) {
        sendCommand(kPreviousTrack, nil);
    } else if ([line hasPrefix:@"seek "] && setElapsed) {
        setElapsed([[line substringFromIndex:5] doubleValue]);
        scheduleEmit(0.3);
    } else if ([line hasPrefix:@"shuffle "]) {
        sendCommand(kSetShuffleMode, @{ @"kMRMediaRemoteOptionShuffleMode": @([[line substringFromIndex:8] intValue]) });
        scheduleModes(0.5); // Report what the player actually did.
    } else if ([line hasPrefix:@"repeat "]) {
        sendCommand(kSetRepeatMode, @{ @"kMRMediaRemoteOptionRepeatMode": @([[line substringFromIndex:7] intValue]) });
        scheduleModes(0.5);
    }
}

static void readInput(void) {
    char buffer[1024];
    ssize_t n = read(STDIN_FILENO, buffer, sizeof buffer);
    if (n <= 0) exit(0); // The app went away.
    [inputBuffer appendBytes:buffer length:(NSUInteger)n];

    const char *bytes = inputBuffer.bytes;
    NSUInteger start = 0;
    for (NSUInteger i = 0; i < inputBuffer.length; i++) {
        if (bytes[i] != '\n') continue;
        NSString *line = [[NSString alloc] initWithBytes:bytes + start length:i - start encoding:NSUTF8StringEncoding];
        if (line.length) handleCommand(line);
        start = i + 1;
    }
    [inputBuffer replaceBytesInRange:NSMakeRange(0, start) withBytes:NULL length:0];
}

static NSString *notificationName(void *handle, const char *symbol) {
    NSString *__strong *ptr = (NSString *__strong *)dlsym(handle, symbol);
    return (ptr && *ptr) ? *ptr : [NSString stringWithUTF8String:symbol];
}

// Entry point, called by perl's DynaLoader as an XSUB (arguments unused).
void boot_NowPlayingHelper(void *interpreter, void *cv) {
    void *mr = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    if (!mr) exit(1);

    getInfo = (GetInfoFn)dlsym(mr, "MRMediaRemoteGetNowPlayingInfo");
    getIsPlaying = (GetIsPlayingFn)dlsym(mr, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    getClient = (GetClientFn)dlsym(mr, "MRMediaRemoteGetNowPlayingClient");
    clientBundleID = (ClientStringFn)dlsym(mr, "MRNowPlayingClientGetBundleIdentifier");
    clientParentBundleID = (ClientStringFn)dlsym(mr, "MRNowPlayingClientGetParentAppBundleIdentifier");
    sendCommand = (SendCommandFn)dlsym(mr, "MRMediaRemoteSendCommand");
    setElapsed = (SetElapsedFn)dlsym(mr, "MRMediaRemoteSetElapsedTime");
    getLocalOrigin = (GetLocalOriginFn)dlsym(mr, "MRMediaRemoteGetLocalOrigin");
    getCommands = (GetCommandsFn)dlsym(mr, "MRMediaRemoteGetSupportedCommandsForOrigin");
    commandNumber = (CommandNumberFn)dlsym(mr, "MRMediaRemoteCommandInfoGetCommand");
    commandEnabled = (CommandEnabledFn)dlsym(mr, "MRMediaRemoteCommandInfoGetEnabled");
    copyCommandValue = (CopyCommandValueFn)dlsym(mr, "MRMediaRemoteCommandInfoCopyValueForKey");
    RegisterFn registerForNotifications = (RegisterFn)dlsym(mr, "MRMediaRemoteRegisterForNowPlayingNotifications");
    if (!getInfo || !getIsPlaying || !sendCommand || !registerForNotifications) exit(1);

    registerForNotifications(dispatch_get_main_queue());
    const char *names[] = {
        "kMRMediaRemoteNowPlayingInfoDidChangeNotification",
        "kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
        "kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
    };
    for (int i = 0; i < 3; i++) {
        [NSNotificationCenter.defaultCenter addObserverForName:notificationName(mr, names[i])
                                                        object:nil
                                                         queue:nil
                                                    usingBlock:^(NSNotification *note) { scheduleEmit(0.05); }];
    }

    const char *modeNames[] = {
        "kMRMediaRemoteSupportedCommandsDidChangeNotification",
        "kMRMediaRemotePlayerSupportedCommandsDidChangeNotification",
        // The name macOS 27 really posts; it differs from the constant above.
        "_MRMediaRemotePlayerSupportedCommandsDidChangeNotification",
        "kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
    };
    for (int i = 0; i < 4; i++) {
        [NSNotificationCenter.defaultCenter addObserverForName:notificationName(mr, modeNames[i])
                                                        object:nil
                                                         queue:nil
                                                    usingBlock:^(NSNotification *note) { scheduleModes(0.1); }];
    }

    inputBuffer = [NSMutableData data];
    dispatch_source_t input = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, STDIN_FILENO, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(input, ^{ readInput(); });
    dispatch_resume(input);

    emitNow();
    emitModes();
    CFRunLoopRun();
    exit(0);
}
