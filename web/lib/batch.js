/* Continuous-lookup input parser (pure). UMD: window.TouitsuBatch.
 * Splits committed search text into words for the "连续查词" batch:
 * - half/full-width spaces, tabs and newlines separate words;
 * - "..." / “...” keep spaces inside one word (quotes removed);
 * - empty segments and consecutive duplicates are dropped;
 * - the caller decides what to do when the limit is exceeded. */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TouitsuBatch = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  var MAX_WORDS = 10;
  var OPEN_QUOTE = "\"“";
  var CLOSE_QUOTE = "\"”";
  var SEP = /[\s　]/;

  function parse(text) {
    var src = text == null ? "" : String(text);
    var words = [];
    var quoted = [];
    var segments = 0;
    var buf = "";
    var inQuote = false;
    var wasQuoted = false;

    function push() {
      var word = buf.trim();
      if (word) {
        segments += 1;
        if (!words.length || words[words.length - 1] !== word) {
          words.push(word);
          quoted.push(wasQuoted);
        }
      }
      buf = "";
      wasQuoted = false;
    }

    for (var i = 0; i < src.length; i++) {
      var ch = src[i];
      if (inQuote) {
        if (CLOSE_QUOTE.indexOf(ch) >= 0) {
          inQuote = false;
        } else {
          buf += ch;
          if (!SEP.test(ch)) wasQuoted = true;
        }
        continue;
      }
      if (OPEN_QUOTE.indexOf(ch) >= 0) {
        inQuote = true;
        continue;
      }
      if (SEP.test(ch)) {
        push();
        continue;
      }
      buf += ch;
    }
    push();

    var trimmed = src.trim();
    var singleQuoted = segments === 1 && words.length === 1 && quoted[0] &&
      trimmed.length >= 2 &&
      OPEN_QUOTE.indexOf(trimmed[0]) >= 0 &&
      CLOSE_QUOTE.indexOf(trimmed[trimmed.length - 1]) >= 0;

    return {
      words: words,
      quoted: quoted,
      segments: segments,
      overLimit: words.length > MAX_WORDS,
      singleQuoted: singleQuoted,
    };
  }

  return {
    MAX_WORDS: MAX_WORDS,
    parse: parse,
  };
});
