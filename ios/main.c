// The whole app is the Odin static library (liblostlink.a). This file only
// exists because an Xcode app target needs a C `main`.
extern int lostlink_main(int argc, char *argv[]);

int main(int argc, char *argv[]) {
    return lostlink_main(argc, argv);
}
