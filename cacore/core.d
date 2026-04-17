module cacore.core;

import std.stdio;
import std.string;
import std.algorithm;
import std.conv;
import std.range;
import std.file;
import std.path;
import std.process; 

struct CaInterpreter {
    string[string] variables;
    CaInterpreter*[string] importedModules; 
    bool allTypesEnabled = false;
    bool isReturning = false; 
    string[] lines;
    size_t pc = 0;

    // ANSI Colors for Errors
    const string RED = "\x1b[91m";
    const string YELLOW = "\x1b[33m";
    const string GREY = "\x1b[90m";
    const string BLUE = "\x1b[34m";
    const string RESET = "\x1b[0m";

    void execute(string code) {
        lines = code.splitLines();
        pc = 0;
        isReturning = false;

        while (pc < lines.length && !isReturning) {
            string line = lines[pc]; 
            processLine(line);
        }
    }

private:
    void throwError(string type, string message, string lineContent, size_t lineNum, size_t colNum) {
        writeln(RED, "error: ", YELLOW, type, RESET);
        writeln(GREY, "    ", lineContent.strip(), RESET);
        
        string pointer = "    ";
        for(size_t i = 0; i < colNum; i++) pointer ~= " ";
        writeln(RED, pointer, "^", RESET);
        
        writeln(BLUE, "line: ", lineNum + 1, ", col: ", colNum + 1, RESET);
        writeln(RED, message, RESET);
        
        isReturning = true; 
    }

    void processLine(string rawLine) {
        string line = rawLine.strip();
        size_t currentLineIdx = pc;
        pc++; 

        if (line.empty || line.startsWith("//") || line.startsWith("class") || 
            line == "}" || line == "{" || line.startsWith("void"))
            return;

        if (line == "hold") { stdin.readln(); return; }
        if (line == "return") { isReturning = true; return; }
        if (line == "var.all") { allTypesEnabled = true; return; }

        if (line.startsWith("import ")) { handleImport(line, rawLine, currentLineIdx); return; }
        if (line.startsWith("os.")) { handleOSCall(line); return; }
        if (line.startsWith("foreach ")) { handleForeach(line); return; }
        if (line.startsWith("while")) { handleWhile(line); return; }
        if (line.startsWith("if")) { handleIf(line); return; }
        
        if (line.startsWith("output(")) { 
            if (!line.endsWith(")")) {
                throwError("Syntax error", "Missing closing parenthesis.", rawLine, currentLineIdx, rawLine.indexOf("("));
                return;
            }
            handleOutput(line); 
            return; 
        }

        if (line.canFind("=")) {
            handleAssignment(line, rawLine, currentLineIdx);
        } else if (line.canFind(".") && line.canFind("(")) {
            handleMemberCall(line, rawLine, currentLineIdx);
        } else {
            size_t firstChar = rawLine.length - rawLine.stripLeft().length;
            throwError("Syntax error", "Unrecognized statement or invalid command.", rawLine, currentLineIdx, firstChar);
        }
    }

    void handleAssignment(string line, string rawLine, size_t lineIdx) {
        auto parts = line.split("=");
        if (parts.length < 2) return;
        string name = parts[0].strip().split(" ").back;
        string valPart = parts[1].strip().replace(";", "");

        if (valPart == "input()") {
            variables[name] = readln().strip();
            return;
        }

        // --- MATH PRIORITY CHECK ---
        string[] mathOps = ["+", "-", "*", "/"];
        foreach (op; mathOps) {
            if (valPart.canFind(op)) {
                auto mParts = valPart.split(op);
                string leftRaw = mParts[0].strip();
                string rightRaw = mParts[1].strip();

                bool isMath = (leftRaw.isNumeric || leftRaw in variables) && 
                              (rightRaw.isNumeric || rightRaw in variables);

                if (isMath && !leftRaw.startsWith("\"")) {
                    double left = resolveValue(leftRaw);
                    double right = resolveValue(rightRaw);

                    if (op == "/" && right == 0) {
                        throwError("Math error", "Attempted to divide by zero.", rawLine, lineIdx, rawLine.indexOf("/"));
                        return;
                    }

                    if (op == "+") variables[name] = (left + right).to!string;
                    if (op == "-") variables[name] = (left - right).to!string;
                    if (op == "*") variables[name] = (left * right).to!string;
                    if (op == "/") variables[name] = (left / right).to!string;
                    return;
                }
            }
        }

        // --- STRING CONCATENATION FALLBACK ---
        if (valPart.canFind("+")) {
            auto sParts = valPart.split("+");
            string res = "";
            foreach(p; sParts) {
                string pS = p.strip();
                if (pS in variables) res ~= variables[pS];
                else res ~= pS.replace("\"", "");
            }
            variables[name] = res;
            return;
        }

        if (valPart.canFind(".") && !valPart.canFind(" ")) {
             variables[name] = resolveValue(valPart).to!string;
        } else {
             variables[name] = valPart.replace("\"", "");
        }
    }

    double resolveValue(string input) {
        string t = input.strip();
        if (t.canFind(".")) {
            auto parts = t.split(".");
            if (parts[0] in importedModules) {
                auto mod = importedModules[parts[0]];
                if (parts[1] in mod.variables) return mod.variables[parts[1]].to!double;
            }
        }
        if (t in variables) return variables[t].to!double;
        if (t.isNumeric) return t.to!double;
        return 0;
    }

    void handleOutput(string line) {
        auto content = line[line.indexOf("(")+1 .. line.lastIndexOf(")")].strip();
        if (content.canFind("+")) {
            auto parts = content.split("+");
            string result = "";
            foreach (p; parts) {
                string part = p.strip();
                if (part.startsWith("\"")) result ~= part[1..$-1];
                else if (part in variables) result ~= variables[part];
                else result ~= part;
            }
            writeln(result);
        } else {
            if (content.startsWith("\"")) writeln(content[1..$-1]);
            else if (content in variables) writeln(variables[content]);
            else writeln(content);
        }
    }

    void handleImport(string line, string rawLine, size_t lineIdx) {
        string rawPath = line["import ".length .. $].strip().replace(";", "");
        string fileName = rawPath.replace(".", "/") ~ ".ca";
        if (!exists(fileName)) {
            throwError("Not such module", "Module not found: " ~ rawPath, rawLine, lineIdx, rawLine.indexOf(rawPath));
            return;
        }
        auto subInterp = new CaInterpreter();
        subInterp.execute(readText(fileName));
        importedModules[baseName(rawPath.replace(".", "/"))] = subInterp;
    }

    void handleOSCall(string line) {
        auto firstParen = line.indexOf("(");
        auto lastParen = line.lastIndexOf(")");
        if (firstParen == -1 || lastParen == -1) return;
        string func = line[3 .. firstParen].strip();
        string argsRaw = line[firstParen + 1 .. lastParen].strip();
        auto args = argsRaw.split(",").map!(a => a.strip().replace("\"", "")).array;
        foreach(ref a; args) if (a in variables) a = variables[a];

        switch (func) {
            case "write": if (args.length >= 2) std.file.write(args[0], args[1]); break;
            case "run": if (args.length >= 1) spawnShell(args[0]).wait(); break;
            case "delete": if (args.length >= 1 && exists(args[0])) std.file.remove(args[0]); break;
            default: break;
        }
    }

    void handleIf(string line) {
        string cond = line[2..$].strip().replace("{", "").strip();
        if (!checkCondition(cond)) pc = findClosingBrace(pc);
    }

    void handleWhile(string line) {
        size_t startPc = pc;
        size_t endPc = findClosingBrace(pc);
        string cond = line[5..$].strip().replace("{", "").strip();
        while (checkCondition(cond) && !isReturning) {
            pc = startPc;
            executeSubBlock(endPc);
        }
        pc = endPc;
    }

    bool checkCondition(string cond) {
        string op = cond.canFind("==") ? "==" : (cond.canFind("<") ? "<" : (cond.canFind(">") ? ">" : ""));
        if (op == "") return false;
        auto parts = cond.split(op);
        double left = resolveValue(parts[0]);
        double right = resolveValue(parts[1]);
        if (op == "==") {
            string lVal = (parts[0].strip() in variables) ? variables[parts[0].strip()] : parts[0].strip().replace("\"", "");
            string rVal = parts[1].strip().replace("\"", "");
            return lVal == rVal;
        }
        if (op == "<") return left < right;
        if (op == ">") return left > right;
        return false;
    }

    void executeSubBlock(size_t endAt) {
        while (pc < endAt && !isReturning) processLine(lines[pc]);
    }

    size_t findClosingBrace(size_t start) {
        int depth = 1;
        for (size_t i = start; i < lines.length; i++) {
            if (lines[i].canFind("{")) depth++;
            if (lines[i].canFind("}")) depth--;
            if (depth == 0) return i;
        }
        return lines.length;
    }

    void handleMemberCall(string line, string rawLine, size_t lineIdx) { /* logic */ }
    void handleForeach(string line) { /* logic */ }
}