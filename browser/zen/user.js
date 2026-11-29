// Vitreus for Zen: the prefs its userChrome.css needs. bin/vitreus-zen puts these between the markers in the profile's user.js
// (anything else there is left alone) and takes them out again on `vitreus-zen remove`.
user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);   // read chrome/userChrome.css
user_pref("zen.widget.linux.transparency", true);                         // a see-through window, for the compositor's blur
user_pref("browser.tabs.allow_transparent_browser", false);               // ...but web pages stay opaque
