# Ship the app languages in both Apple bundles

The macOS listing still showed only English with CFBundleLocalizations
alone. Keep the declaration and give Xcode an InfoPlist.strings variant
for each Flutter locale. The files contain only a comment, so no app
name or permission text is overridden.

Xcode copied all 22 tables into each scratch resource bundle. MainMenu
and both storyboards still resolved from Base. Foundation can report a
locale twice with both declarations present, but chose the same languages.
The listing itself needs checking after each platform's next submission.

The bundle localization test follows Runner's Resources phase to the
variant group and checks its files against the supported locales.
