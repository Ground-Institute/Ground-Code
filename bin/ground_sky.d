module ground_sky;

// "like, even sky, you would think it doesnt have to be the same binary."
import sky : handleSky;

extern (C) int main(int argc, const(char)** argv) {
    {
        import deathnote : leaveDeathNotes;
        leaveDeathNotes("ground_sky");
    }
    import standing : standWhereStarted;
    standWhereStarted("ground_sky", argv);
    return handleSky(argc, argv);
}
