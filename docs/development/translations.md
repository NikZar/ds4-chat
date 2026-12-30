# Languages and translations

The app speaks English, Spanish, French, Italian and German. It follows the language of the Mac, and
uses English if that is not among these. In the settings, "Appearance and language", you can choose
another one: it applies the next time the app opens. Dates, times and numbers always follow the region
of the Mac.

The texts of the iPhone app are in `iphone/Localizable.xcstrings`. Those of the Mac are in `translations/Localizable.xcstrings`, Apple's standard format: it opens with Xcode.
**To add a language**, just add it there (in Xcode, "+" at the bottom) and in `InfoPlist.xcstrings`,
then run `./build.sh`: it appears by itself in the settings and in the dictation too.

In the code, texts are written in English: `Text("…")`, or `String(localized: "…")` where a string is
needed. `./build.sh` (which needs Xcode) adds the new ones to the catalog and marks those no longer
used; `swift test` fails while a translation, a plural or a value to fill in is missing.
Chats, commands with their results and the instructions for the model are not translated.
