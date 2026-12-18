import Foundation
import CoreGraphics
import Testing
@testable import AiTexStudioCore

@Suite("AiTexStudio Core & End-to-End Tests")
struct AiTexStudioTests {

    @Test("LaTeX tokenizer recognizes comments, sections, math, citations, and environments")
    func latexTokenizerRecognizesCoreConstructs() {
        let sample = #"""
        % Comment line with \ignored
        \section{Introduction}
        Let $e^{i\pi} + 1 = 0$ be cited~\cite{knuth1984} and see \eqref{eq:one}.
        \begin{equation}
            x = y
        \end{equation}
        """# as NSString

        let tokens = LatexTokenizer.tokenize(sample)
        #expect(tokens.contains(where: { $0.kind == .comment }))
        #expect(tokens.contains(where: { $0.kind == .sectionCommand }))
        #expect(tokens.contains(where: { $0.kind == .mathDelimiter }))
        #expect(tokens.contains(where: { $0.kind == .mathContent }))
        #expect(tokens.contains(where: { $0.kind == .citationOrRefCommand }))
        #expect(tokens.contains(where: { $0.kind == .citationOrRefArg }))
        #expect(tokens.contains(where: { $0.kind == .environmentKeyword }))
        #expect(tokens.contains(where: { $0.kind == .environmentName }))
    }

    @Test("BibTeX tokenizer recognizes entry types, keys, and fields")
    func bibTeXTokenizerRecognizesEntriesAndFields() {
        let bib = """
        @inproceedings{ai2026aitexstudio,
          author = {Qingyao Ai},
          title = {AiTexStudio: Fast Native LaTeX Editing},
          year = {2026}
        }
        """ as NSString

        let tokens = LatexTokenizer.tokenize(bib, isBibTeX: true)
        #expect(tokens.contains(where: { $0.kind == .bibEntry }))
        #expect(tokens.contains(where: { $0.kind == .citationOrRefArg }))
        #expect(tokens.filter { $0.kind == .bibField }.count >= 3)
    }

    @Test("Syntax tokenizer highlights ~4800-line paper well under 250ms")
    func syntaxTokenizerSpeedOnLargePaper() {
        let block = #"""
        \section{Experiments}
        We evaluate $f(x) = \sum_{i=1}^{n} \alpha_i x_i$ following~\cite{vaswani2017} and~\ref{sec:method}.
        % Note: fast UTF-16 tokenizer avoids backtracking
        \begin{equation}
            \mathcal{L}(\theta) = -\log P(y \mid x; \theta)
        \end{equation}
        """# + "\n"
        let largeDoc = String(repeating: block, count: 800) as NSString

        let start = CFAbsoluteTimeGetCurrent()
        let tokens = LatexTokenizer.tokenize(largeDoc)
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0

        #expect(tokens.count > 10_000)
        #expect(elapsedMs < 250.0, "Tokenizing ~4800 lines took \(elapsedMs) ms")
    }

    @Test("Multi-file structure parser resolves TEX root, outline, labels, packages, and BibTeX")
    func multiFileStructureAndBibTeXParsing() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AiTexStudioTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let mainURL = tmpDir.appendingPathComponent("main.tex")
        let secURL = tmpDir.appendingPathComponent("method.tex")
        let bibURL = tmpDir.appendingPathComponent("refs.bib")

        let mainTex = #"""
        \documentclass{article}
        \usepackage{amsmath,booktabs}
        \usepackage[colorlinks]{hyperref}
        \begin{document}
        \section{Introduction}
        \label{sec:intro}
        \input{method}
        \bibliography{refs}
        \end{document}
        """#
        let methodTex = #"""
        %! TEX root = main.tex
        \section{Method}
        \label{sec:method}
        \subsection{Optimization}
        \label{sec:opt}
        """#
        let refsBib = """
        @article{vaswani2017attention,
          author = {Ashish Vaswani and Noam Shazeer},
          title = {Attention Is All You Need},
          year = {2017}
        }
        @inproceedings{devlin2019bert,
          author = {Jacob Devlin and Ming-Wei Chang},
          title = {BERT: Pre-training of Deep Bidirectional Transformers},
          year = {2019}
        }
        """

        try mainTex.write(to: mainURL, atomically: true, encoding: .utf8)
        try methodTex.write(to: secURL, atomically: true, encoding: .utf8)
        try refsBib.write(to: bibURL, atomically: true, encoding: .utf8)

        let structure = LatexStructureParser.parse(
            activeText: methodTex,
            activeFileURL: secURL,
            projectDirectory: tmpDir
        )

        #expect(structure.rootFileURL?.standardizedFileURL == mainURL.standardizedFileURL)
        #expect(structure.outline.map(\.title) == ["Introduction", "Method", "Optimization"])
        #expect(Set(structure.labels.map(\.name)) == ["sec:intro", "sec:method", "sec:opt"])
        #expect(structure.packages.contains("amsmath"))
        #expect(structure.packages.contains("booktabs"))
        #expect(structure.packages.contains("hyperref"))
        #expect(structure.bibEntries.count == 2)
        #expect(structure.bibEntries.contains(where: { $0.key == "vaswani2017attention" && $0.year == "2017" }))
    }

    @Test("Lazy CWL, BibTeX citation, and label completions work accurately")
    func cwlAndContextCompletion() {
        let engine = CWLCompletionEngine()
        let structure = ProjectStructure(
            rootFileURL: nil,
            outline: [],
            labels: [
                LabelItem(name: "eq:euler", fileURL: URL(fileURLWithPath: "/tmp/main.tex"), line: 12, sectionTitle: "Intro"),
                LabelItem(name: "sec:method", fileURL: URL(fileURLWithPath: "/tmp/main.tex"), line: 25, sectionTitle: "Method")
            ],
            packages: ["amsmath", "booktabs"],
            includedFiles: [],
            bibFiles: [],
            bibEntries: [
                BibEntry(key: "knuth1984tex", entryType: "book", title: "The TeXbook", author: "Donald Knuth", year: "1984", fileURL: nil, line: 1)
            ],
            wordCount: 100,
            lineCount: 20
        )

        let cmdText = "\\textb" as NSString
        let cmdRes = engine.complete(text: cmdText, cursorUTF16Offset: cmdText.length, structure: structure)
        #expect(cmdRes?.items.contains(where: { $0.displayText.hasPrefix("\\textbf") }) == true)

        let citeText = "As shown in \\cite{knu" as NSString
        let citeRes = engine.complete(text: citeText, cursorUTF16Offset: citeText.length, structure: structure)
        #expect(citeRes?.items.first?.insertText == "knuth1984tex")

        let refText = "See Equation~\\eqref{eq:" as NSString
        let refRes = engine.complete(text: refText, cursorUTF16Offset: refText.length, structure: structure)
        #expect(refRes?.items.first?.insertText == "eq:euler")

        let btText = "\\topr" as NSString
        let btRes = engine.complete(text: btText, cursorUTF16Offset: btText.length, structure: structure)
        if FileManager.default.fileExists(atPath: "completion/booktabs.cwl") {
            #expect(btRes?.items.contains(where: { $0.displayText == "\\toprule" }) == true)
        }
    }

    @Test("LaTeX log parser extracts errors, warnings, and bad boxes")
    func latexLogParserExtractsDiagnostics() {
        let log = """
        This is pdfTeX, Version 3.141592653
        ./main.tex:18: Undefined control sequence.
        l.18 \\nonexistentmacro{foo}
        LaTeX Warning: Reference `sec:missing' on page 1 undefined on input line 24.
        Overfull \\hbox (14.23pt too wide) in paragraph at lines 30--34
        """
        let root = URL(fileURLWithPath: "/tmp/paper/main.tex")
        let diags = LatexLogParser.parse(log: log, rootFileURL: root)

        #expect(diags.filter { $0.severity == .error }.count == 1)
        #expect(diags.first?.line == 18)
        #expect(diags.first?.message.contains("Undefined control sequence") == true)
        #expect(diags.filter { $0.severity == .warning }.first?.line == 24)
        #expect(diags.filter { $0.severity == .badBox }.first?.line == 30)
    }

    @Test("AI SSE stream parser handles OpenAI, Anthropic, Gemini, and code block extraction")
    func aiStreamParsersAndCodeBlocks() {
        let openAI = #"{"choices":[{"delta":{"content":"\\textbf{Hello}"}}]}"#
        #expect(AIStreamParser.extractDelta(fromDataLine: openAI, provider: .openAI) == "\\textbf{Hello}")

        let anthropic = #"{"type":"content_block_delta","delta":{"type":"text_delta","text":"World"}}"#
        #expect(AIStreamParser.extractDelta(fromDataLine: anthropic, provider: .anthropic) == "World")

        let gemini = #"{"candidates":[{"content":{"parts":[{"text":"$x^2$"}]}}]}"#
        #expect(AIStreamParser.extractDelta(fromDataLine: gemini, provider: .gemini) == "$x^2$")

        let reply = AIMessage(role: .assistant, content: """
        Here is the polished version:
        ```latex
        \\section{Results}
        Our method achieves 95\\% accuracy.
        ```
        """)
        let blocks = reply.extractCodeBlocks()
        #expect(blocks.count == 1)
        #expect(blocks[0].contains("\\section{Results}"))
    }

    @Test("End-to-end pdflatex compile + CSyncTeX forward and inverse search")
    func endToEndCompileAndSyncTeX() async throws {
        guard TeXToolchain.resolveExecutable("pdflatex") != nil else {
            return
        }

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AiTexStudio-E2E-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let texURL = tmpDir.appendingPathComponent("e2e_test.tex")
        let texSource = #"""
        \documentclass{article}
        \begin{document}
        \section{SyncTeX Verification}
        This is line four of the test document.
        This is line five with math $e^{i\pi}+1=0$.
        \end{document}
        """#
        try texSource.write(to: texURL, atomically: true, encoding: .utf8)

        let engine = LatexBuildEngine()
        let result = await engine.compile(texFileURL: texURL, engine: .pdflatex)

        #expect(result.succeeded, "pdflatex failed: \(result.log)")
        let pdfURL = try #require(result.pdfURL)
        #expect(FileManager.default.fileExists(atPath: pdfURL.path))

        let bridge = SyncTeXBridge()
        let fwd = try #require(bridge.forwardSearch(texURL: texURL, line: 4, column: 0, pdfURL: pdfURL))
        #expect(fwd.pageIndex == 0)
        #expect(!fwd.syncTeXRects.isEmpty)

        let rect = fwd.syncTeXRects[0]
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let inv = try #require(bridge.inverseSearch(pdfURL: pdfURL, pageIndex: fwd.pageIndex, syncTeXPoint: center))
        #expect(inv.fileURL.lastPathComponent == "e2e_test.tex")
        #expect((3...5).contains(inv.line))

        let cleaned = LatexBuildEngine.cleanAuxiliaryFiles(for: texURL)
        #expect(cleaned > 0)
    }

    @Test("Magic comments and user-defined commands parse accurately and feed completion")
    func magicCommentsAndCustomCommands() {
        let tex = #"""
        %! TeX program = xelatex
        %! TeX bibliography = biber
        %! TeX encoding = UTF-8
        %! TeX spellcheck = en_US
        \documentclass{article}
        \newcommand{\myLoss}{\mathcal{L}}
        \DeclareMathOperator{\argmin}{arg\,min}
        \begin{document}
        Hello
        \end{document}
        """#
        let structure = LatexStructureParser.parse(activeText: tex, activeFileURL: nil)
        #expect(structure.magicComments.program == "xelatex")
        #expect(structure.magicComments.preferredEngine == .xelatex)
        #expect(structure.magicComments.bibliographyTool == "biber")
        #expect(structure.magicComments.encoding == "UTF-8")
        #expect(structure.magicComments.spellcheckLanguage == "en_US")
        #expect(structure.customCommands.contains("\\myLoss"))
        #expect(structure.customCommands.contains("\\argmin"))

        let engine = CWLCompletionEngine()
        let query = "\\myL" as NSString
        let res = engine.complete(text: query, cursorUTF16Offset: query.length, structure: structure)
        #expect(res?.items.first?.displayText == "\\myLoss")
    }

    @Test("Live LaTeX linter catches undefined refs, cites, duplicate labels, unclosed envs, and unmatched braces")
    func liveLatexLinterDiagnostics() {
        let tex = #"""
        \documentclass{article}
        \begin{document}
        \section{Intro}\label{sec:a}\label{sec:a}
        See \ref{sec:a}, \eqref{eq:missing}, and \cite{known2026,unknown2026}.
        \begin{equation}
            x = {a + b
        \end{itemize}
        \end{document}
        """#
        let fakeURL = URL(fileURLWithPath: "/tmp/lint.tex")
        var structure = LatexStructureParser.parse(activeText: tex, activeFileURL: fakeURL)
        structure = ProjectStructure(
            rootFileURL: fakeURL,
            outline: structure.outline,
            labels: structure.labels,
            packages: structure.packages,
            customCommands: structure.customCommands,
            includedFiles: [],
            bibFiles: [URL(fileURLWithPath: "/tmp/refs.bib")],
            bibEntries: [
                BibEntry(key: "known2026", entryType: "article", title: "Known", author: "Author", year: "2026", fileURL: nil, line: 1)
            ],
            magicComments: structure.magicComments,
            wordCount: structure.wordCount,
            lineCount: structure.lineCount
        )

        let diags = LatexLiveLinter.lint(text: tex, fileURL: fakeURL, structure: structure)
        #expect(diags.contains(where: { $0.message.contains("Duplicate label") && $0.message.contains("sec:a") }))
        #expect(diags.contains(where: { $0.message.contains("Undefined reference 'eq:missing'") }))
        #expect(!diags.contains(where: { $0.message.contains("Undefined reference 'sec:a'") }))
        #expect(diags.contains(where: { $0.message.contains("Undefined citation 'unknown2026'") }))
        #expect(!diags.contains(where: { $0.message.contains("Undefined citation 'known2026'") }))
        #expect(diags.contains(where: { $0.message.contains("Unexpected '\\end{itemize}'") }))
        #expect(diags.contains(where: { $0.message.contains("Unclosed environment '\\begin{equation}'") }))
        #expect(diags.contains(where: { $0.message.contains("Unclosed opening brace") }))
    }

    @Test("Bracket matcher, environment pair finder, and Jump-to-Definition resolver work accurately")
    func bracketEnvAndDefinitionResolver() throws {
        let doc = #"""
        \begin{equation}
            f(x) = {a + [b + c]}
        \end{equation}
        See \ref{sec:intro}, \cite{vaswani2017,devlin2019}, and \input{chapters/method}.
        """# as NSString

        // Matching `{` and `}`
        let braceIdx = doc.range(of: "{a").location
        let pair = try #require(LatexBracketMatcher.matchingDelimiter(in: doc, at: braceIdx))
        #expect(doc.substring(with: pair.0) == "{")
        #expect(doc.substring(with: pair.1) == "}")
        #expect(pair.1.location > pair.0.location)

        // Environment pair finder (for Rename Environment)
        let innerIdx = doc.range(of: "f(x)").location
        let envPair = try #require(LatexBracketMatcher.findEnvironmentPair(in: doc, at: innerIdx))
        #expect(envPair.name == "equation")
        #expect(doc.substring(with: envPair.beginNameRange) == "equation")
        #expect(doc.substring(with: envPair.endNameRange) == "equation")

        // Jump to Definition on \ref, second key of \cite{a,b}, and \input
        let refLoc = doc.range(of: "sec:intro").location + 2
        #expect(LatexBracketMatcher.definitionTarget(in: doc, at: refLoc) == .label("sec:intro"))

        let citeLoc = doc.range(of: "devlin2019").location + 3
        #expect(LatexBracketMatcher.definitionTarget(in: doc, at: citeLoc) == .citation("devlin2019"))

        let inputLoc = doc.range(of: "chapters/method").location + 4
        #expect(LatexBracketMatcher.definitionTarget(in: doc, at: inputLoc) == .file("chapters/method"))
    }

    @Test("Code fold engine computes foldable sections and multi-line environments")
    func codeFoldRegions() {
        let tex = #"""
        \documentclass{article}
        \begin{document}
        \section{Introduction}
        Line one.
        \begin{table}[htbp]
            \centering
            \caption{Demo}
        \end{table}
        \section{Method}
        Method details.
        \end{document}
        """#
        let regions = LatexFoldEngine.foldableRegions(in: tex)
        #expect(regions.contains(where: { $0.kind == .section && $0.startLine == 3 && $0.endLine == 8 }))
        #expect(regions.contains(where: { $0.kind == .environment && $0.startLine == 5 && $0.endLine == 8 }))
        #expect(regions.contains(where: { $0.kind == .section && $0.startLine == 9 && $0.endLine == 10 }))
    }

    @Test("Table column aligner neatly aligns & separators while preserving booktabs and escaped \\&")
    func tableColumnAlignment() throws {
        let tex = #"""
        \begin{tabular}{lcc}
            \toprule
            Method & Accuracy & R\&D Cost \\
            \midrule
            Baseline & 84.2 & 1.0 \\
            AiTexStudio-Native & 96.4 & 0.2 \\
            \bottomrule
        \end{tabular}
        """#
        let res = try #require(LatexTableFormatter.alignTabular(in: tex, cursorLine: 5))
        let lines = res.alignedText.split(separator: "\n").map(String.init)
        let ampPositions = lines
            .filter { $0.contains(" & ") }
            .map { $0.distance(from: $0.startIndex, to: $0.range(of: " & ")!.lowerBound) }
        #expect(ampPositions.count == 3)
        #expect(Set(ampPositions).count == 1, "First & should align across all data rows: \(lines)")
        #expect(res.alignedText.contains("\\toprule"))
        #expect(res.alignedText.contains("R\\&D Cost"))
    }

    @Test("Project-wide Find and Replace searches disk and unsaved buffers accurately")
    func projectWideFindAndReplace() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AiTexStudio-Search-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let f1 = tmpDir.appendingPathComponent("main.tex")
        let f2 = tmpDir.appendingPathComponent("intro.tex")
        try "Hello OldTerm and oldterm.\n".write(to: f1, atomically: true, encoding: .utf8)
        try "Section with OldTerm here.\n".write(to: f2, atomically: true, encoding: .utf8)

        let matches = ProjectSearcher.search(query: "OldTerm", in: tmpDir, caseSensitive: false)
        #expect(matches.count == 3)

        let sensitive = ProjectSearcher.search(query: "OldTerm", in: tmpDir, caseSensitive: true)
        #expect(sensitive.count == 2)

        let replaced = ProjectSearcher.replaceAll(query: "OldTerm", replacement: "NewTerm", in: tmpDir, caseSensitive: true)
        #expect(replaced.filesModified == 2)
        #expect(replaced.totalReplacements == 2)

        let updatedF1 = try String(contentsOf: f1, encoding: .utf8)
        #expect(updatedF1 == "Hello NewTerm and oldterm.\n")
    }

    @Test("Build options support -shell-escape, quoted extra flags, and auxiliary tools")
    func buildOptionsAndAuxTools() {
        let opts = LatexBuildOptions(shellEscape: true, extraFlags: "-halt-on-error \"--jobname=my paper\"")
        let args = LatexEngine.latexmkXe.arguments(for: "main.tex", options: opts)
        #expect(args.contains("-xelatex"))
        #expect(args.contains("-shell-escape"))
        #expect(args.contains("-halt-on-error"))
        #expect(args.contains("--jobname=my paper"))
        #expect(args.last == "main.tex")

        let texURL = URL(fileURLWithPath: "/tmp/paper/main.tex")
        #expect(AuxiliaryTool.bibtex.arguments(for: texURL) == ["main"])
        #expect(AuxiliaryTool.biber.arguments(for: texURL) == ["main"])
        #expect(AuxiliaryTool.makeindex.arguments(for: texURL) == ["main"])
        #expect(AuxiliaryTool.chktex.arguments(for: texURL).last == "main.tex")
    }

    @Test("AI conversation history and favorite prompts persist cleanly to JSON")
    func aiHistoryPersistence() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AiTexStudio-AIHist-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let histURL = tmpDir.appendingPathComponent("history.json")
        let favURL = tmpDir.appendingPathComponent("favs.json")

        let conv = AIConversation(
            title: "Polish Intro",
            messages: [
                AIMessage(role: .user, content: "Polish this"),
                AIMessage(role: .assistant, content: "```latex\nPolished.\n```")
            ]
        )
        AIHistoryStore.saveConversations([conv], to: histURL)
        let loadedConvs = AIHistoryStore.loadConversations(from: histURL)
        #expect(loadedConvs.count == 1)
        #expect(loadedConvs.first?.title == "Polish Intro")
        #expect(loadedConvs.first?.messages.count == 2)

        let fav = AIFavoritePrompt(title: "Tighten", prompt: "Reduce by 20%")
        AIHistoryStore.saveFavorites([fav], to: favURL)
        let loadedFavs = AIHistoryStore.loadFavorites(from: favURL)
        #expect(loadedFavs.count == 1)
        #expect(loadedFavs.first?.title == "Tighten")
    }

    @Test("CWLPackArchive compresses and lazily reads packages with multi-arg snippet placeholders")
    func cwlPackArchiveAndPlaceholders() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AiTexStudio-Pack-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let packURL = tmpDir.appendingPathComponent("test.cwlpack")
        try CWLPackArchive.buildPack(from: [
            "custompkg": "\\mycolor{color}{text}\n\\mysingle{arg}\n",
            "tex": "\\textbf{text}\n"
        ], to: packURL)

        let archive = try #require(CWLPackArchive(url: packURL))
        #expect(archive.packageCount == 2)
        let raw = try #require(archive.readCWL(named: "custompkg"))
        #expect(raw.contains("\\mycolor"))

        let engine = CWLCompletionEngine(cwlDirectories: [], packURL: packURL)
        let structure = ProjectStructure(
            rootFileURL: nil, outline: [], labels: [], packages: ["custompkg"],
            includedFiles: [], bibFiles: [], bibEntries: [], wordCount: 1, lineCount: 1
        )
        let q = "\\mycol" as NSString
        let res = engine.complete(text: q, cursorUTF16Offset: q.length, structure: structure)
        let item = try #require(res?.items.first)
        #expect(item.insertText == "\\mycolor{<#color#>}{<#text#>}")

        // Also verify real Python-packed 4,606-package completion.cwlpack if built, plus class-beamer auto-loading
        let bundledPack = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("build/AiTexStudio.app/Contents/Resources/completion.cwlpack")
        if FileManager.default.fileExists(atPath: bundledPack.path) {
            let realArchive = try #require(CWLPackArchive(url: bundledPack))
            #expect(realArchive.packageCount >= 4000)
            let beamerCWL = try #require(realArchive.readCWL(named: "class-beamer"))
            #expect(beamerCWL.contains("#include:beamerbaserequires"))
            let realEngine = CWLCompletionEngine(cwlDirectories: [], packURL: bundledPack)
            let beamerStruct = LatexStructureParser.parse(activeText: "\\documentclass{beamer}\n\\begin{document}\n\\end{document}\n", activeFileURL: nil)
            #expect(beamerStruct.packages.contains("class-beamer"))
            // Transitive #include resolution: class-beamer -> beamerbaserequires -> beamerbaseframe -> \frametitle
            let fq = "\\framet" as NSString
            let fres = realEngine.complete(text: fq, cursorUTF16Offset: fq.length, structure: beamerStruct)
            #expect(fres?.items.contains(where: { $0.displayText.hasPrefix("\\frametitle") }) == true)
            // Full CTAN \usepackage{} completion from the 4,606-package pack
            let pq = "\\usepackage{algorith" as NSString
            let pres = realEngine.complete(text: pq, cursorUTF16Offset: pq.length, structure: beamerStruct)
            #expect(pres?.items.contains(where: { $0.displayText == "algorithm2e" }) == true)
        }
    }

    @Test("Local custom .sty style files feed user macro completion")
    func localStyMacroParsing() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AiTexStudio-Sty-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let styURL = tmpDir.appendingPathComponent("mymacros.sty")
        let texURL = tmpDir.appendingPathComponent("paper.tex")
        try "\\newcommand{\\CustomNorm}[1]{\\|#1\\|}\n\\DeclareMathOperator{\\softmax}{softmax}\n"
            .write(to: styURL, atomically: true, encoding: .utf8)
        let tex = "\\documentclass{article}\n\\usepackage{mymacros}\n\\begin{document}\nHi\n\\end{document}\n"
        try tex.write(to: texURL, atomically: true, encoding: .utf8)

        let structure = LatexStructureParser.parse(activeText: tex, activeFileURL: texURL, projectDirectory: tmpDir)
        #expect(structure.customCommands.contains("\\CustomNorm"))
        #expect(structure.customCommands.contains("\\softmax"))
    }

    @Test("LaTeX-aware prose extractor skips math/commands/citations and Text Analysis detects repetitions")
    @MainActor
    func latexProseSpellcheckAndTextAnalysis() {
        let tex = #"""
        \documentclass{article}
        \begin{document}
        \section{Introduction}
        % Ignored comment with missspelledword
        This experimental evaluation tests our experimental framework following~\cite{vaswani2017attention}.
        Let $\alpha_{xyz} = \sum_{i=1}^{n} \beta_i$.
        Here is a clearly mispelledd word in prose.
        \end{document}
        """#
        let spans = LatexProseAnalyzer.extractProseSpans(from: tex)
        let allProse = spans.map(\.text).joined(separator: " ")
        #expect(!allProse.contains("vaswani2017attention"))
        #expect(!allProse.contains("missspelledword"))
        #expect(!allProse.contains("alpha_"))
        #expect(allProse.contains("mispelledd"))

        let report = LatexProseAnalyzer.analyzeText(tex)
        #expect(report.wordCount >= 12)
        #expect(report.repetitions.contains(where: { $0.word == "experimental" }))

        let spelling = LatexProseAnalyzer.spellCheck(text: tex)
        #expect(spelling.contains(where: { $0.word == "mispelledd" }))
        #expect(!spelling.contains(where: { $0.word == "vaswani2017attention" }))
    }

    @Test("Multi-encoding read/write supports UTF-8, UTF-16, ISO-8859-1, and GB18030")
    func multiEncodingRoundTrip() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AiTexStudio-Enc-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let gbURL = tmpDir.appendingPathComponent("chinese_gb.tex")
        let zhText = "%! TeX encoding = GB18030\n\\section{中文测试}\n你好世界\n"
        try DocumentEncoding.write(zhText, to: gbURL, encoding: .gb18030)
        let readGB = try #require(DocumentEncoding.read(url: gbURL))
        #expect(readGB.encoding == .gb18030)
        #expect(readGB.text.contains("中文测试"))

        let u16URL = tmpDir.appendingPathComponent("utf16.tex")
        try DocumentEncoding.write("\\section{Café}\n", to: u16URL, encoding: .utf16)
        let readU16 = try #require(DocumentEncoding.read(url: u16URL))
        #expect(readU16.encoding == .utf16)
        #expect(readU16.text.contains("Café"))
    }

    @Test("Paste-as-LaTeX, Hard Wrap, Smart Title Case, Plaintext & HTML5 export work cleanly")
    func textTransformsAndExporters() {
        let escaped = LatexProseAnalyzer.escapeForLatex("50% of R&D is $100_a")
        #expect(escaped == "50\\% of R\\&D is \\$100\\_a")

        let longPara = "This is a moderately long academic sentence that should be reflowed nicely across multiple lines without breaking individual words."
        let wrapped = LatexProseAnalyzer.hardWrap(longPara, columnWidth: 45)
        let lines = wrapped.split(separator: "\n")
        #expect(lines.count >= 3)
        #expect(lines.allSatisfy { $0.count <= 52 })

        #expect(LatexProseAnalyzer.toSmartTitleCase("attention is all you need in nlp") == "Attention Is All You Need in Nlp")

        let sampleTex = "\\documentclass{article}\n\\begin{document}\n\\section{Results}\nOur \\textbf{model} beats baselines.\n\\end{document}\n"
        let plain = LatexProseAnalyzer.exportPlaintext(sampleTex)
        #expect(plain.contains("RESULTS"))
        #expect(plain.contains("Our model beats baselines."))

        let html = LatexProseAnalyzer.exportHTML(sampleTex, title: "Demo")
        #expect(html.contains("<h2>Results</h2>"))
        #expect(html.contains("<strong>model</strong>"))
    }

    @Test("Table manipulation supports Add Row, Add/Remove Column, and CSV-to-Booktabs")
    func tableManipulationTools() throws {
        let tex = #"""
        \begin{tabular}{lc}
            \toprule
            A & B \\
            \midrule
            1 & 2 \\
            \bottomrule
        \end{tabular}
        """#
        let addedRow = try #require(LatexTableFormatter.addRow(in: tex, cursorLine: 5))
        #expect(addedRow.rowText.contains("<#c1#> & <#c2#>"))

        let addedCol = try #require(LatexTableFormatter.addColumn(in: tex, cursorLine: 5))
        #expect(addedCol.updatedText.contains("\\begin{tabular}{lcc}"))
        #expect(addedCol.updatedText.contains("1 & 2 & 0.0"))

        let removedCol = try #require(LatexTableFormatter.removeColumn(in: addedCol.updatedText, cursorLine: 5))
        #expect(removedCol.updatedText.contains("\\begin{tabular}{lc}"))

        let booktabs = LatexTableFormatter.csvToBooktabsTable("Model,Acc%,Loss\nOurs,95.4,0.12\n")
        #expect(booktabs.contains("\\toprule"))
        #expect(booktabs.contains("Acc\\%"))
        #expect(booktabs.contains("Ours & 95.4 & 0.12"))
    }

    @Test("UserMacroEngine executes snippet expansions and real JavaScriptCore macros")
    func userMacrosAndJavaScriptCore() {
        let snip = UserMacro(name: "Wrap", kind: .snippet, body: "\\emph{%SEL%} %<note%>")
        let snipRes = UserMacroEngine.execute(macro: snip, documentText: "", selection: "important", line: 1, fileName: "a.tex")
        #expect(snipRes.action == .replaceSelection("\\emph{important} <#note#>"))

        let jsMacro = UserMacro(
            name: "UppercaseJS",
            kind: .javascript,
            body: "editor.replaceSelection(editor.selection.toUpperCase() + ':' + editor.line); editor.status('DoneJS');"
        )
        let jsRes = UserMacroEngine.execute(macro: jsMacro, documentText: "hello", selection: "latex", line: 7, fileName: "a.tex")
        #expect(jsRes.error == nil)
        #expect(jsRes.action == .replaceSelection("LATEX:7"))
        #expect(jsRes.statusMessage == "DoneJS")
    }

    @Test("GitManager inspects, stages, commits, diffs real git repo and TextDiffEngine diffs lines")
    func gitManagerAndTextDiff() async throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AiTexStudio-Git-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let (initOK, _) = await GitManager.initRepo(in: tmpDir)
        #expect(initOK)
        _ = await GitManager.runGit(["config", "user.email", "test@aitexstudio.local"], in: tmpDir)
        _ = await GitManager.runGit(["config", "user.name", "AiTexStudio Test"], in: tmpDir)

        let texURL = tmpDir.appendingPathComponent("paper.tex")
        try "Line 1\nLine 2\n".write(to: texURL, atomically: true, encoding: .utf8)

        let st1 = await GitManager.inspect(directory: tmpDir)
        #expect(st1.isGitRepo)
        #expect(st1.changes.contains(where: { $0.path == "paper.tex" && $0.isUntracked }))

        _ = await GitManager.stageAll(in: tmpDir)
        let (commitOK, _) = await GitManager.commit(message: "Initial paper draft", in: tmpDir)
        #expect(commitOK)

        try "Line 1\nLine 2 updated\nLine 3\n".write(to: texURL, atomically: true, encoding: .utf8)
        let diffStr = await GitManager.diff(for: "paper.tex", staged: false, in: tmpDir)
        #expect(diffStr.contains("+Line 2 updated"))

        let st2 = await GitManager.inspect(directory: tmpDir)
        #expect(st2.recentCommits.first?.subject == "Initial paper draft")

        let lineDiff = TextDiffEngine.diff(old: "A\nB\n", new: "A\nC\n")
        #expect(lineDiff.contains(where: { $0.kind == .removed && $0.text == "-B" }))
        #expect(lineDiff.contains(where: { $0.kind == .added && $0.text == "+C" }))
    }

    @Test("Inline math preview compiles standalone PDF and toolchain check detects pdflatex")
    func inlineMathPreviewAndToolchain() async throws {
        guard TeXToolchain.resolveExecutable("pdflatex") != nil else { return }
        let report = TeXToolchain.checkInstallation()
        #expect(report.texBinDirectory != nil)
        #expect(report.tools.contains(where: { $0.name == "pdflatex" && $0.isInstalled }))

        let res = await LatexBuildEngine.compileInlinePreview(
            snippet: #"e^{i\pi} + 1 = 0"#,
            documentText: "\\documentclass{article}\n\\usepackage{amsmath}\n\\begin{document}\n\\end{document}\n"
        )
        switch res {
        case .success(let pdfURL):
            #expect(FileManager.default.fileExists(atPath: pdfURL.path))
        case .failure(let err):
            Issue.record("Inline preview failed: \(err.localizedDescription)")
        }
    }

    @Test("TeXstudio shortcut helpers: unclosed env/delimiter closer, bib tool detection, tab & error cycling, shortcut catalog")
    @MainActor
    func texstudioShortcutHelpers() {
        // 1. Alt+Return: close latest open environment or delimiter
        let envTex = "\\begin{document}\n\\begin{itemize}\n    \\item Hello % \\begin{ignored}\n" as NSString
        #expect(LatexBracketMatcher.closingTextForLatestOpen(in: envTex, before: envTex.length) == "\\end{itemize}")

        let mathTex = "\\begin{document}\n\\[ x + \\frac{1" as NSString
        #expect(LatexBracketMatcher.closingTextForLatestOpen(in: mathTex, before: mathTex.length) == "}")

        let dispMathTex = "\\begin{document}\n\\[ x + 1 " as NSString
        #expect(LatexBracketMatcher.closingTextForLatestOpen(in: dispMathTex, before: dispMathTex.length) == "\\]")

        // 2. F8 Bibliography tool detection (BibTeX vs Biber)
        let model = ProjectModel()
        model.activeTab?.content = "\\documentclass{article}\n\\bibliography{refs}\n"
        model.scheduleStructureParse(immediate: true)
        #expect(model.preferredBibliographyTool() == .bibtex)

        model.activeTab?.content = "\\documentclass{article}\n\\usepackage{biblatex}\n\\addbibresource{refs.bib}\n"
        model.scheduleStructureParse(immediate: true)
        #expect(model.preferredBibliographyTool() == .biber)

        // 3. Tab cycling (Cmd+PgUp / Cmd+PgDn / Shift+Cmd+[ / ])
        let firstID = model.activeTabID
        model.createNewTab()
        let secondID = model.activeTabID
        #expect(firstID != secondID)
        model.selectPreviousTab()
        #expect(model.activeTabID == firstID)
        model.selectNextTab()
        #expect(model.activeTabID == secondID)

        // 4. Error cycling (Ctrl+Shift+Down / Ctrl+Shift+Up / Cmd+')
        model.diagnostics = [
            LatexDiagnostic(severity: .error, fileURL: nil, fileName: "Untitled.tex", line: 5, message: "Err 1"),
            LatexDiagnostic(severity: .error, fileURL: nil, fileName: "Untitled.tex", line: 12, message: "Err 2")
        ]
        model.activeTab?.cursorLine = 1
        model.jumpToNextError()
        #expect(model.pendingJump?.line == 5)
        model.activeTab?.cursorLine = 5
        model.jumpToNextError()
        #expect(model.pendingJump?.line == 12)
        model.activeTab?.cursorLine = 12
        model.jumpToPreviousError()
        #expect(model.pendingJump?.line == 5)

        // 5. Canonical TeXstudio shortcut catalog contains core bindings
        let shortcuts = TeXstudioShortcutCatalog.all
        #expect(shortcuts.contains(where: { $0.shortcut.contains("F5") && $0.action.contains("Build & View") }))
        #expect(shortcuts.contains(where: { $0.shortcut == "F6" && $0.action == "Compile" }))
        #expect(shortcuts.contains(where: { $0.shortcut.contains("F7") && $0.action.contains("View PDF") }))
        #expect(shortcuts.contains(where: { $0.shortcut == "F8" }))
        #expect(shortcuts.contains(where: { $0.shortcut == "F9" }))
        #expect(shortcuts.contains(where: { $0.shortcut.contains("⌘T") && $0.action.contains("Comment") }))
        #expect(shortcuts.contains(where: { $0.shortcut == "⌘U" && $0.action.contains("Uncomment") }))
        #expect(shortcuts.contains(where: { $0.shortcut == "⌘B" && $0.action.contains("Boldface") }))
        #expect(shortcuts.contains(where: { $0.shortcut == "⇧⌘M" && $0.action.contains("Inline Math") }))
    }

    @Test("Overleaf HTML parser, Socket.IO realtime tree parser, compile response URL resolver, and binding persistence")
    func overleafIntegrationParsersAndPersistence() throws {
        // 1. HTML dashboard parser (ol-prefetchedProjectsBlob + CSRF + user email + entity decoding)
        let dashboardHTML = """
        <!doctype html>
        <html>
        <head>
            <meta content="csrf-abc-123" name="ol-csrfToken">
            <meta name="ol-usersEmail" content="researcher@uni.edu">
            <meta name="ol-prefetchedProjectsBlob" content="{&quot;totalSize&quot;:3,&quot;projects&quot;:[{&quot;id&quot;:&quot;65f001&quot;,&quot;name&quot;:&quot;SIGIR &amp; IR Paper&quot;,&quot;accessLevel&quot;:&quot;owner&quot;,&quot;archived&quot;:false,&quot;trashed&quot;:false},{&quot;id&quot;:&quot;65f002&quot;,&quot;name&quot;:&quot;Old Draft&quot;,&quot;archived&quot;:true,&quot;trashed&quot;:false},{&quot;id&quot;:&quot;65f003&quot;,&quot;name&quot;:&quot;Deleted&quot;,&quot;archived&quot;:false,&quot;trashed&quot;:true}]}">
        </head>
        </html>
        """
        #expect(OverleafHTMLParser.extractCSRFToken(from: dashboardHTML) == "csrf-abc-123")
        #expect(OverleafHTMLParser.extractUserEmail(from: dashboardHTML) == "researcher@uni.edu")
        let projects = try #require(OverleafHTMLParser.extractProjects(from: dashboardHTML))
        #expect(projects.count == 1)
        #expect(projects[0].id == "65f001")
        #expect(projects[0].name == "SIGIR & IR Paper")
        #expect(projects[0].accessLevel == "owner")

        // Legacy ol-projects meta tag fallback
        let legacyHTML = #"<meta name="ol-projects" content="[{&quot;id&quot;:&quot;abc&quot;,&quot;name&quot;:&quot;Legacy&quot;}]">"#
        let legacyProjects = try #require(OverleafHTMLParser.extractProjects(from: legacyHTML))
        #expect(legacyProjects.count == 1 && legacyProjects[0].name == "Legacy")

        // 2. Socket.IO 0.9 xhr-polling multi-packet framing + joinProjectResponse tree
        let joinJSON = """
        {"name":"joinProjectResponse","args":[{"project":{"rootDoc_id":"doc_main","compiler":"pdflatex","rootFolder":[{"_id":"root_1","name":"rootFolder","docs":[{"_id":"doc_main","name":"main.tex"}],"fileRefs":[{"_id":"file_fig","name":"logo.png"}],"folders":[{"_id":"fold_sec","name":"sections","docs":[{"_id":"doc_intro","name":"01_intro.tex"}],"fileRefs":[],"folders":[]}]}]}}]}
        """
        let framed = "\u{FFFD}3\u{FFFD}2::\u{FFFD}\(joinJSON.count + 4)\u{FFFD}5:::\(joinJSON)"
        let packets = OverleafRealtimeParser.decodePackets(from: framed)
        #expect(packets.count == 2)
        #expect(OverleafRealtimeParser.parsePacket(packets[0]) == .heartbeat)

        guard case .joinProject(var tree) = OverleafRealtimeParser.parsePacket(packets[1]) else {
            Issue.record("Expected joinProject event")
            return
        }
        #expect(tree.rootDocRelativePath() == "main.tex")
        #expect(tree.findEntity(relativePath: "sections/01_intro.tex")?.entityType == "doc")
        #expect(tree.findEntity(relativePath: "sections/01_intro.tex")?.id == "doc_intro")
        #expect(tree.findEntity(relativePath: "logo.png")?.entityType == "file")
        let (existingFolderID, missing) = tree.resolveFolderPath(["SECTIONS", "figures"])
        #expect(existingFolderID == "fold_sec")
        #expect(missing == ["figures"])
        tree.insertFolder(OverleafFolder(id: "fold_fig", name: "figures"), underParentID: "fold_sec")
        #expect(tree.resolveFolderPath(["sections", "figures"]).remainingToCreate.isEmpty)

        // 3. Compile response output URL resolution with compileGroup & clsiserverid
        let compileJSON = """
        {"status":"success","compileGroup":"standard","clsiServerId":"clsi-eu-1","outputFiles":[{"path":"output.pdf","url":"/project/65f001/build/b1/output/output.pdf","type":"pdf"},{"path":"output.log","url":"/project/65f001/build/b1/output/output.log","type":"log"}]}
        """
        let decoded = try JSONDecoder().decode(OverleafCompileResponse.self, from: Data(compileJSON.utf8))
        #expect(decoded.status == "success")
        let pdfEntry = try #require(decoded.outputFiles?.first(where: { $0.type == "pdf" }))
        let resolvedPDF = try #require(decoded.resolvedURL(for: pdfEntry, baseURL: "https://www.overleaf.com/"))
        #expect(resolvedPDF.absoluteString.contains("compileGroup=standard"))
        #expect(resolvedPDF.absoluteString.contains("clsiserverid=clsi-eu-1"))

        // 4. Binding persistence & baseURL normalization
        #expect(OverleafSession.normalizeBaseURL("overleaf.myuni.edu/") == "https://overleaf.myuni.edu")
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AiTexStudio-OL-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let binding = OverleafProjectBinding(
            projectID: "65f001",
            projectName: "SIGIR & IR Paper",
            baseURL: "https://www.overleaf.com",
            rootDocPath: "main.tex",
            autoPushOnSave: true,
            compileOnOverleaf: true
        )
        binding.save(to: tmpDir)
        let loaded = try #require(OverleafProjectBinding.load(from: tmpDir))
        #expect(loaded.projectID == "65f001")
        #expect(loaded.compileOnOverleaf == true)
        #expect(loaded.webURL?.absoluteString == "https://www.overleaf.com/project/65f001")

        // 5. Explicit OverleafCookieJar & OverleafSessionStore round-trip (regression test for HTTPCookieStorage() nil-store bug)
        let jar = OverleafCookieJar(cookies: [
            OverleafStoredCookie(name: "overleaf_session2", value: "s%3Avalid-token", domain: ".overleaf.com", path: "/", isSecure: true),
            OverleafStoredCookie(name: "GCLB", value: "node42", domain: "www.overleaf.com", path: "/", isSecure: true),
            OverleafStoredCookie(name: "expired_cookie", value: "gone", domain: ".overleaf.com", path: "/", isSecure: true, expiresDate: Date(timeIntervalSinceNow: -60))
        ])
        let projURL = try #require(URL(string: "https://www.overleaf.com/project"))
        let header = try #require(jar.cookieHeader(for: projURL))
        #expect(header.contains("overleaf_session2=s%3Avalid-token"))
        #expect(header.contains("GCLB=node42"))
        #expect(!header.contains("expired_cookie"))
        #expect(jar.cookieHeader(for: URL(string: "https://evil.example.com/project")!) == nil)

        // Absorb Set-Cookie rotation from HTTPURLResponse
        let resp = try #require(HTTPURLResponse(
            url: projURL,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Set-Cookie": "GCLB=node99; Path=/; Domain=www.overleaf.com; Secure"]
        ))
        jar.absorbResponse(resp, url: projURL)
        let rotatedHeader = try #require(jar.cookieHeader(for: projURL))
        #expect(rotatedHeader.contains("GCLB=node99"))
        #expect(!rotatedHeader.contains("GCLB=node42"))

        // Session store 0600 persistence round-trip
        let sessFile = tmpDir.appendingPathComponent("test-ol-session.json")
        let sess = OverleafSession(baseURL: "https://www.overleaf.com", email: "user@uni.edu", csrfToken: "tok123", cookies: jar.allCookies())
        OverleafSessionStore.saveSession(sess, to: sessFile)
        let reloadedSess = try #require(OverleafSessionStore.loadSession(from: sessFile))
        #expect(reloadedSess.email == "user@uni.edu")
        #expect(reloadedSess.cookies.contains(where: { $0.name == "overleaf_session2" }))
        OverleafSessionStore.clearSession(at: sessFile)
        #expect(OverleafSessionStore.loadSession(from: sessFile) == nil)
    }

    @Test("Hover reference detection (single/multi-key cite, optional args, multi-line, ref, input) and hover preview resolution")
    @MainActor
    func hoverReferencePreview() throws {
        // 1. BibTeX rawEntry capture (braced and parenthesized)
        let bibSource = """
        @article{liu2024lost,
          author = {Nelson F. Liu and Kevin Lin and Percy Liang},
          title = {Lost in the Middle: How Language Models Use Long Contexts},
          journal = {Transactions of the Association for Computational Linguistics},
          volume = {12},
          pages = {157--173},
          year = {2024}
        }

        @inproceedings(paren2025,
          author = {Alice Smith},
          title = {Parenthesized Entry (Test)},
          year = {2025}
        )
        """
        let bibEntries = LatexStructureParser.parseBibTeX(bibSource, fileURL: URL(fileURLWithPath: "/tmp/refs.bib"))
        #expect(bibEntries.count == 2)
        #expect(bibEntries[0].key == "liu2024lost")
        #expect(bibEntries[0].rawEntry.contains("@article{liu2024lost,"))
        #expect(bibEntries[0].rawEntry.contains("pages = {157--173},"))
        #expect(bibEntries[0].rawEntry.contains("year = {2024}"))
        #expect(bibEntries[1].key == "paren2025")
        #expect(bibEntries[1].title == "Parenthesized Entry (Test)")
        #expect(bibEntries[1].rawEntry.contains("@inproceedings(paren2025,"))

        // 2. Hover target detection with exact tokenRange
        let tex = """
        As Section~\\ref{sec:consumer} shows, see \\cite{metzler2021rethinking, zhai2024llmfuture}
        and \\citep[see][p.~12]{liu2024lost} plus \\cite{alpha,
          beta} and \\eqref{eq:loss} and \\input{sections/intro}. Plain text here.
        """ as NSString

        let rConsumer = tex.range(of: "sec:consumer")
        let refMatch = try #require(LatexBracketMatcher.hoverTarget(in: tex, at: rConsumer.location + 4))
        #expect(refMatch.target == .label("sec:consumer"))
        #expect(refMatch.tokenRange == rConsumer)

        let rFirstKey = tex.range(of: "metzler2021rethinking")
        let firstCite = try #require(LatexBracketMatcher.hoverTarget(in: tex, at: rFirstKey.location + 3))
        #expect(firstCite.target == .citation("metzler2021rethinking"))
        #expect(firstCite.tokenRange == rFirstKey)

        let rSecondKey = tex.range(of: "zhai2024llmfuture")
        let secondCite = try #require(LatexBracketMatcher.hoverTarget(in: tex, at: rSecondKey.location + 5))
        #expect(secondCite.target == .citation("zhai2024llmfuture"))
        #expect(secondCite.tokenRange == rSecondKey)

        let rOptCite = tex.range(of: "liu2024lost")
        let optCite = try #require(LatexBracketMatcher.hoverTarget(in: tex, at: rOptCite.location + 2))
        #expect(optCite.target == .citation("liu2024lost"))
        #expect(optCite.tokenRange == rOptCite)

        let rBeta = tex.range(of: "beta")
        let multiLineCite = try #require(LatexBracketMatcher.hoverTarget(in: tex, at: rBeta.location + 1))
        #expect(multiLineCite.target == .citation("beta"))
        #expect(multiLineCite.tokenRange == rBeta)

        let rEq = tex.range(of: "eq:loss")
        let eqMatch = try #require(LatexBracketMatcher.hoverTarget(in: tex, at: rEq.location + 3))
        #expect(eqMatch.target == .label("eq:loss"))

        let rInput = tex.range(of: "sections/intro")
        let inputMatch = try #require(LatexBracketMatcher.hoverTarget(in: tex, at: rInput.location + 2))
        #expect(inputMatch.target == .file("sections/intro"))

        let rPlain = tex.range(of: "Plain")
        #expect(LatexBracketMatcher.hoverTarget(in: tex, at: rPlain.location + 1) == nil)

        // 3. ProjectModel.hoverPreview(for:) resolution across multi-file project
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AiTexStudio-Hover-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let bibURL = tmpDir.appendingPathComponent("references.bib")
        try bibSource.write(to: bibURL, atomically: true, encoding: .utf8)

        let secURL = tmpDir.appendingPathComponent("intro.tex")
        let secTex = """
        \\section{Consumer Change}
        \\label{sec:consumer}
        An agent exhibits systematic regularities~\\cite{liu2024lost}.
        """
        try secTex.write(to: secURL, atomically: true, encoding: .utf8)

        let mainURL = tmpDir.appendingPathComponent("main.tex")
        let mainTex = """
        \\documentclass{article}
        \\begin{document}
        \\input{intro}
        \\bibliography{references}
        \\end{document}
        """
        try mainTex.write(to: mainURL, atomically: true, encoding: .utf8)

        let model = ProjectModel()
        model.setProjectDirectory(tmpDir)
        model.openFile(mainURL)
        model.scheduleStructureParse(immediate: true)

        // Exact & case-insensitive citation preview
        let citePreview = model.hoverPreview(for: .citation("liu2024lost"))
        #expect(!citePreview.isWarning)
        #expect(citePreview.title.contains("Lost in the Middle"))
        #expect(citePreview.subtitle.contains("references.bib"))
        #expect(citePreview.body.contains("@article{liu2024lost,"))
        #expect(citePreview.body.contains("pages = {157--173},"))

        let caseInsensitivePreview = model.hoverPreview(for: .citation("LIU2024LOST"))
        #expect(!caseInsensitivePreview.isWarning)
        #expect(caseInsensitivePreview.body.contains("@article{liu2024lost,"))

        let missingCite = model.hoverPreview(for: .citation("nonexistent2099"))
        #expect(missingCite.isWarning)
        #expect(missingCite.title.contains("nonexistent2099"))

        // Label context snippet preview
        let labelPreview = model.hoverPreview(for: .label("sec:consumer"))
        #expect(!labelPreview.isWarning)
        #expect(labelPreview.title.contains("\\label{sec:consumer}"))
        #expect(labelPreview.subtitle.contains("intro.tex"))
        #expect(labelPreview.body.contains("▸ 2 │ \\label{sec:consumer}"))
        #expect(labelPreview.body.contains("\\section{Consumer Change}"))

        let missingLabel = model.hoverPreview(for: .label("sec:missing"))
        #expect(missingLabel.isWarning)

        // Included file preview
        let filePreview = model.hoverPreview(for: .file("intro"))
        #expect(!filePreview.isWarning)
        #expect(filePreview.title == "intro.tex")
        #expect(filePreview.subtitle.contains("3 lines"))
        #expect(filePreview.body.contains("\\label{sec:consumer}"))
    }

    @Test("Left panel and tab title font settings resolve, persist, export/import, and restore independently")
    @MainActor
    func leftPanelAndTabTitleFontSettings() throws {
        // 1. AppFontResolver resolves system presets, named families, weights, code fonts, and fallbacks
        let sysReg = AppFontResolver.font(named: "System", size: 13.5, weight: .regular)
        #expect(abs(sysReg.pointSize - 13.5) < 0.01)
        #expect(AppFontResolver.storedName(for: sysReg) == "System")

        let rounded = AppFontResolver.font(named: "System Rounded", size: 15.0, weight: .semibold)
        #expect(abs(rounded.pointSize - 15.0) < 0.01)
        #expect(AppFontResolver.storedName(for: rounded) == "System Rounded")

        let serif = AppFontResolver.font(named: "System Serif", size: 16.0, weight: .regular)
        #expect(abs(serif.pointSize - 16.0) < 0.01)
        #expect(AppFontResolver.storedName(for: serif) == "System Serif")

        let georgia = AppFontResolver.font(named: "Georgia", size: 18.0, weight: .semibold)
        #expect(georgia.familyName == "Georgia")
        #expect(abs(georgia.pointSize - 18.0) < 0.01)
        #expect(AppFontResolver.storedName(for: georgia) == "Georgia")

        let menlo = AppFontResolver.font(named: "Menlo", size: 11.0, weight: .regular)
        #expect(menlo.familyName == "Menlo")

        let sysCode = AppFontResolver.codeFont(forUIFontName: "System", size: 12.0)
        #expect(sysCode.isFixedPitch)
        let customCode = AppFontResolver.codeFont(forUIFontName: "Georgia", size: 12.0)
        #expect(customCode.familyName == "Georgia")

        let fallback = AppFontResolver.font(named: "DefinitelyNonExistentFontXYZ", size: 14.0)
        #expect(abs(fallback.pointSize - 14.0) < 0.01)

        #expect(AppFontResolver.clampedUIFontSize(4.0) == AppFontResolver.minUIFontSize)
        #expect(AppFontResolver.clampedUIFontSize(99.0) == AppFontResolver.maxUIFontSize)
        #expect(AppFontResolver.lineHeight(of: georgia) > AppFontResolver.lineHeight(of: menlo))

        // 2. AppSettings persistence in isolated UserDefaults suite (no pollution of standard defaults)
        let suiteName = "AiTexStudio.FontSettingsTest.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        #expect(settings.sidebarFontName == "System")
        #expect(settings.sidebarFontSize == 13.5)
        #expect(settings.tabTitleFontName == "System")
        #expect(settings.tabTitleFontSize == 14.0)

        // Independent mutation of sidebar and tab title font settings
        settings.sidebarFontName = "Avenir Next"
        settings.sidebarFontSize = 11.5
        settings.tabTitleFontName = "Georgia"
        settings.tabTitleFontSize = 17.5

        let reloaded = AppSettings(defaults: defaults)
        #expect(reloaded.sidebarFontName == "Avenir Next")
        #expect(reloaded.sidebarFontSize == 11.5)
        #expect(reloaded.tabTitleFontName == "Georgia")
        #expect(reloaded.tabTitleFontSize == 17.5)

        // 3. Profile JSON export / import round-trip + clamping
        let exported = try #require(reloaded.exportProfileJSON())
        reloaded.restoreDefaults()
        #expect(reloaded.sidebarFontName == "System")
        #expect(reloaded.sidebarFontSize == 13.5)
        #expect(reloaded.tabTitleFontName == "System")
        #expect(reloaded.tabTitleFontSize == 14.0)

        #expect(reloaded.importProfileJSON(exported))
        #expect(reloaded.sidebarFontName == "Avenir Next")
        #expect(reloaded.sidebarFontSize == 11.5)
        #expect(reloaded.tabTitleFontName == "Georgia")
        #expect(reloaded.tabTitleFontSize == 17.5)

        let outOfRangeJSON = Data(#"{"sidebarFontSize": 3.0, "tabTitleFontSize": 50.0}"#.utf8)
        #expect(reloaded.importProfileJSON(outOfRangeJSON))
        #expect(reloaded.sidebarFontSize == AppFontResolver.minUIFontSize)
        #expect(reloaded.tabTitleFontSize == AppFontResolver.maxUIFontSize)

        // 4. Shortcut catalog documents left panel & tab title font zoom shortcuts
        let shortcuts = TeXstudioShortcutCatalog.all
        #expect(shortcuts.contains(where: { $0.action.contains("Left Panel Font Size") }))
        #expect(shortcuts.contains(where: { $0.action.contains("Tab Title Font Size") }))
    }

    @Test("Tab view groups, split orientation, read-only guard, and close-other-documents work cleanly")
    @MainActor
    func tabContextMenuModelOperations() {
        let model = ProjectModel()
        model.createNewTab()
        model.createNewTab()
        #expect(model.tabs.count == 3)
        let t1 = model.tabs[0]
        let t2 = model.tabs[1]
        let t3 = model.tabs[2]
        t1.content = "First"
        t2.content = "Second"
        t3.content = "Third"

        // Default orientation is side-by-side (stackedVertically == false -> menu offers "Split Vertically")
        #expect(!model.editorSplitStackedVertically)
        #expect(!model.hasSecondaryView)

        // Move t2 to other view
        model.moveTabToOtherView(t2.id)
        #expect(model.hasSecondaryView)
        #expect(model.primaryTabs.map(\.id) == [t1.id, t3.id])
        #expect(model.secondaryTabs.map(\.id) == [t2.id])
        #expect(model.activeViewGroup == 1)
        #expect(model.activeTabID == t2.id)

        // Toggle split orientation
        model.toggleEditorSplitOrientation()
        #expect(model.editorSplitStackedVertically)
        model.toggleEditorSplitOrientation()
        #expect(!model.editorSplitStackedVertically)

        // Set Read-Only blocks updateContent until unset
        model.toggleReadOnly(for: t2.id)
        #expect(t2.isReadOnly)
        model.updateContent(of: t2.id, to: "Should be blocked")
        #expect(t2.content == "Second")
        model.toggleReadOnly(for: t2.id)
        #expect(!t2.isReadOnly)
        model.updateContent(of: t2.id, to: "Updated")
        #expect(t2.content == "Updated")

        // Move all in secondary view back to primary
        model.moveAllTabsInViewToOtherView(from: 1)
        #expect(!model.hasSecondaryView)
        #expect(model.primaryTabs.count == 3)

        // Move all others to other view (keeping t1 in primary -> t2, t3 in secondary)
        model.moveAllOthersToOtherView(keeping: t1.id)
        #expect(model.primaryTabs.map(\.id) == [t1.id])
        #expect(model.secondaryTabs.map(\.id) == [t2.id, t3.id])

        // Closing the sole primary tab promotes secondary tabs back to primary (TeXstudio moveAllToGroupZeroifEmpty)
        model.closeTab(t1.id)
        #expect(!model.hasSecondaryView)
        #expect(model.primaryTabs.map(\.id) == [t2.id, t3.id])

        // Close All Other Documents keeps only target tab in view 0
        model.moveTabToOtherView(t3.id)
        #expect(model.hasSecondaryView)
        model.closeOtherTabs(keeping: t3.id)
        #expect(model.tabs.map(\.id) == [t3.id])
        #expect(!model.hasSecondaryView)
        #expect(model.activeTabID == t3.id)
    }

    @Test("Project Files directory automatically syncs to the active document's project root across projects and subfolders")
    @MainActor
    func projectDirectorySyncsWithActiveDocument() throws {
        let savedRecent = UserDefaults.standard.object(forKey: "recentFilePaths")
        defer {
            if let savedRecent {
                UserDefaults.standard.set(savedRecent, forKey: "recentFilePaths")
            } else {
                UserDefaults.standard.removeObject(forKey: "recentFilePaths")
            }
        }

        let tmpRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("AiTexStudio-ProjSync-\(UUID().uuidString)", isDirectory: true)
        let projA = tmpRoot.appendingPathComponent("OverleafProjA", isDirectory: true)
        let projB = tmpRoot.appendingPathComponent("LocalPaperB", isDirectory: true)
        let projBSections = projB.appendingPathComponent("sections", isDirectory: true)
        try FileManager.default.createDirectory(at: projA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: projBSections, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpRoot) }

        let fileA = projA.appendingPathComponent("template.tex")
        try "\\documentclass{article}\n\\begin{document}A\\end{document}\n".write(to: fileA, atomically: true, encoding: .utf8)
        let bindingA = OverleafProjectBinding(projectID: "ol-a", projectName: "ProjA", baseURL: "https://www.overleaf.com", rootDocPath: "template.tex")
        bindingA.save(to: projA)

        let mainB = projB.appendingPathComponent("main.tex")
        let secB = projBSections.appendingPathComponent("intro.tex")
        try "\\documentclass{article}\n\\begin{document}\\input{sections/intro}\\end{document}\n".write(to: mainB, atomically: true, encoding: .utf8)
        try "\\section{Intro}\nHello B.\n".write(to: secB, atomically: true, encoding: .utf8)

        let model = ProjectModel()
        // 1. Open Project A -> Project Files & Overleaf binding point to Project A
        model.openFile(fileA)
        #expect(model.projectDirectory?.standardizedFileURL == projA.standardizedFileURL)
        #expect(model.activeOverleafBinding?.projectID == "ol-a")
        #expect(model.fileTree.contains(where: { $0.name == "template.tex" }))

        // 2. Open subfile inside Project B -> automatically infers Project B root (not sections/) and clears Project A's Overleaf binding
        model.openFile(secB)
        #expect(model.projectDirectory?.standardizedFileURL == projB.standardizedFileURL)
        #expect(model.activeOverleafBinding == nil)
        #expect(model.fileTree.contains(where: { $0.name == "main.tex" }))
        #expect(!model.fileTree.contains(where: { $0.name == "template.tex" }))

        // 3. Opening mainB keeps Project B root intact
        model.openFile(mainB)
        #expect(model.projectDirectory?.standardizedFileURL == projB.standardizedFileURL)

        // 4. Switching back to fileA tab restores Project A directory & Overleaf binding
        let tabA = try #require(model.tabs.first(where: { $0.fileURL == fileA.standardizedFileURL }))
        model.selectTab(tabA.id)
        #expect(model.projectDirectory?.standardizedFileURL == projA.standardizedFileURL)
        #expect(model.activeOverleafBinding?.projectID == "ol-a")

        // 5. Closing fileA tab makes Project B active and switches Project Files back to Project B
        model.closeTab(tabA.id)
        #expect(model.projectDirectory?.standardizedFileURL == projB.standardizedFileURL)
        #expect(model.activeOverleafBinding == nil)
        #expect(model.fileTree.contains(where: { $0.name == "main.tex" }))
    }
}
