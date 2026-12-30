module ground_drive;

// "and the driver has the same story."
import ritual : handleDrive;

extern (C) int main(int argc, const(char)** argv) {
    {
        import deathnote : leaveDeathNotes;
        leaveDeathNotes("ground_drive");
    }
    return handleDrive(argc, argv);
}
