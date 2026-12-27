using GLib;

int main(string[] args) {
    Intl.setlocale(LocaleCategory.ALL, "");
    if (args.length == 2 && args[1] == "--heic-supported")
        return Singularity.DynamicWallpaperImporter.heic_supported() ? 0 : 1;
    if (args.length != 2 || !Path.is_absolute(args[1]))
        return 2;

    try {
        stdout.printf("%s", Singularity.DynamicWallpaperImporter.import_file(args[1]));
        return 0;
    } catch (Error error) {
        stderr.printf("%s", error.message);
        return 1;
    }
}
