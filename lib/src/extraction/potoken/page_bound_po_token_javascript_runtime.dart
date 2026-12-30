/// Port of `extraction/potoken/PageBoundPoTokenJavaScriptRuntime.kt`.
///
/// The Kotlin common source declares this interface and platform source sets
/// provide WebView-backed implementations; the Dart port keeps it as the
/// injectable seam hosts implement.
library;

/// A browser page that can run BotGuard, such as a hidden WebView. BotGuard
/// fingerprints the engine, so a plain JavaScript interpreter does not work,
/// and requests must carry the user agent of the engine that really runs.
///
/// The page must be on the origin `https://www.youtube.com` and have run
/// [pageBoundPoTokenScript]. Loading [pageBoundPoTokenOriginUrl] with the
/// script injected at document start does both.
abstract class PageBoundPoTokenJavaScriptRuntime {
  /// Whether the runtime can currently run scripts.
  bool get available;

  /// False only when the runtime can never become [available]. Must not
  /// load a native WebView to find out.
  bool get potentiallyAvailable => available;

  /// Changes when the page reloads, because minters built on the earlier
  /// page stop working.
  int get pageGeneration => 0;

  /// Runs [script] and returns the string it evaluates to. Does not wait
  /// for promises.
  Future<String> evaluate(String script);

  /// Drops BotGuard state. Evaluating [pageBoundPoTokenResetScript] does
  /// this without a reload.
  Future<void> reset();
}

/// A small page on YouTube's origin without scripts or a content security
/// policy of its own.
const String pageBoundPoTokenOriginUrl = 'https://www.youtube.com/robots.txt';

/// Drops BotGuard state without a page reload.
const String pageBoundPoTokenResetScript = '\n'
    '    globalThis.bgVmFunctions = null;\n'
    '    globalThis.poTokenMinter = null;\n'
    '    delete globalThis.__innertubexSignalOutput;\n'
    '    delete globalThis.__innertubexSnapshot;\n'
    '    delete globalThis.__innertubexMinter;\n'
    '    delete globalThis.__innertubexToken;\n'
    '    "reset";\n'
    '    ';

/// Defines the functions that [PageBoundPoTokenMinter] calls.
const String pageBoundPoTokenScript = '\n'
    '    var bgVmFunctions = null;\n'
    '    var poTokenMinter = null;\n'
    '    function loadBotGuard(challengeData) {\n'
    '      var bgVm = window[challengeData.globalName];\n'
    '      bgVmFunctions = null;\n'
    '      if (!bgVm || !bgVm.a) throw new Error("BotGuard VM is unavailable");\n'
    '      var vmLoad = bgVm.a(challengeData.program, function(asyncSnapshotFunction, shutdownFunction, passEventFunction, checkCameraFunction) {\n'
    '        bgVmFunctions = { asyncSnapshotFunction: asyncSnapshotFunction, shutdownFunction: shutdownFunction,\n'
    '          passEventFunction: passEventFunction, checkCameraFunction: checkCameraFunction };\n'
    '      }, true, undefined, function() {}, [[], []], undefined, false,\n'
    '        [function() {}, function() {}, function() {}, function() {}, function() {}]);\n'
    '      return Promise.resolve(vmLoad).then(function() {\n'
    '        return new Promise(function(resolve, reject) {\n'
    '          var attempts = 0;\n'
    '          var interval = setInterval(function() {\n'
    '            if (bgVmFunctions && bgVmFunctions.asyncSnapshotFunction) { clearInterval(interval); resolve(bgVmFunctions); }\n'
    '            else if (++attempts >= 10000) { clearInterval(interval); reject(new Error("Timed out waiting for BotGuard snapshot")); }\n'
    '          }, 1);\n'
    '        });\n'
    '      });\n'
    '    }\n'
    '    function snapshot(vmFunctions, webPoSignalOutput) {\n'
    '      return new Promise(function(resolve, reject) {\n'
    '        try { vmFunctions.asyncSnapshotFunction(function(response) { resolve(response); },\n'
    '          [undefined, undefined, webPoSignalOutput, undefined]); } catch (error) { reject(error); }\n'
    '      });\n'
    '    }\n'
    '    function runBotGuard(challengeData) {\n'
    '      var interpreter = challengeData.interpreterJavascript.privateDoNotAccessOrElseSafeScriptWrappedValue;\n'
    '      if (!interpreter) throw new Error("BotGuard interpreter is unavailable");\n'
    '      new Function(interpreter)();\n'
    '      var webPoSignalOutput = [];\n'
    '      return loadBotGuard({ globalName: challengeData.globalName, program: challengeData.program })\n'
    '        .then(function(vmFunctions) { return snapshot(vmFunctions, webPoSignalOutput); })\n'
    '        .then(function(response) { return { webPoSignalOutput: webPoSignalOutput, botguardResponse: response }; });\n'
    '    }\n'
    '    async function createPoTokenMinter(webPoSignalOutput, integrityToken) {\n'
    '      var getMinter = webPoSignalOutput[0];\n'
    '      if (typeof getMinter !== "function") throw new Error("BotGuard minter factory is unavailable");\n'
    '      poTokenMinter = await getMinter(integrityToken);\n'
    '      if (typeof poTokenMinter !== "function") throw new Error("BotGuard minter is unavailable");\n'
    '    }\n'
    '    async function obtainPoToken(identifier) {\n'
    '      if (!poTokenMinter) throw new Error("BotGuard minter has not been initialized");\n'
    '      var result = await poTokenMinter(identifier);\n'
    '      if (!(result instanceof Uint8Array)) throw new Error("BotGuard returned an invalid token");\n'
    '      return result;\n'
    '    }\n'
    '    ';
