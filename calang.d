import std.stdio;
import std.file;
import cacore.core;

void main(string[] args) {
    if (args.length < 2) {
        writeln("--- C@ Interpreted Language ---");
        writeln("Usage: calang <file.ca>");
        return;
    }

    string filePath = args[1];

    if (!exists(filePath)) {
        writeln("Error: Could not find file ", filePath);
        return;
    }

    try {
        string content = readText(filePath);
        
        // Initialize our custom interpreter
        CaInterpreter interpreter;
        interpreter.execute(content);
        
    } catch (Exception e) {
        writeln("C@ Runtime Error: ", e.msg);
    }
}