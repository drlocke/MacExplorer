import Foundation
import UniformTypeIdentifiers

/// A string literal rule of a language.
public struct SyntaxStringRule: Sendable, Hashable {
    public var open: String
    public var close: String
    /// The escape character (`\`), `nil` for raw strings.
    public var escape: Character?
    /// Whether the literal may span lines.
    public var multiline: Bool

    public init(_ open: String, _ close: String? = nil, escape: Character? = "\\", multiline: Bool = false) {
        self.open = open
        self.close = close ?? open
        self.escape = escape
        self.multiline = multiline
    }
}

/// The lexical rules of a language for the own highlighter (PANE-083, D-31: no tree-sitter).
public struct SyntaxLanguage: Sendable, Hashable, Identifiable {
    public var id: String
    /// The language name shown in the header ("Swift", "Python"); proper names are not
    /// translated. Plain text uses the localized ``plainTextName``.
    public var name: String
    public var extensions: Set<String>
    /// Exact file names ("Makefile", "Dockerfile").
    public var fileNames: Set<String>
    /// Interpreter names in a `#!` line ("python3", "bash").
    public var interpreters: Set<String>
    public var lineComments: [String]
    public var blockComments: [(String, String)]
    public var nestedBlockComments: Bool
    public var strings: [SyntaxStringRule]
    public var keywords: Set<String>
    public var types: Set<String>
    /// Literals and built-in functions (`true`, `nil`, `print`).
    public var builtins: Set<String>
    public var caseInsensitive: Bool
    /// Characters that start an attribute or decorator (`@objc`, `#if`).
    public var attributePrefixes: Set<Character>
    /// A `#` at the start of a line begins a preprocessor directive (C family).
    public var hasPreprocessor: Bool
    /// Characters that start a variable (`$HOME`, `$value`).
    public var variablePrefixes: Set<Character>
    /// Extra characters allowed inside identifiers (`-` in CSS and Lisp).
    public var identifierCharacters: Set<Character>
    /// Identifiers starting with an upper-case letter are types (Swift, Java, Kotlin …).
    public var capitalizedAreTypes: Bool
    /// Markup (HTML, XML): tags, attribute names and entities.
    public var isMarkup: Bool
    /// Every line starting with one of these prefixes is highlighted whole (diff "+"/"-").
    public var linePrefixRules: [(String, SyntaxTokenKind)]

    public init(
        id: String, name: String, extensions: Set<String> = [], fileNames: Set<String> = [], interpreters: Set<String> = [],
        lineComments: [String] = [], blockComments: [(String, String)] = [], nestedBlockComments: Bool = false,
        strings: [SyntaxStringRule] = [SyntaxStringRule("\""), SyntaxStringRule("'")], keywords: Set<String> = [],
        types: Set<String> = [], builtins: Set<String> = [], caseInsensitive: Bool = false, attributePrefixes: Set<Character> = [],
        hasPreprocessor: Bool = false, variablePrefixes: Set<Character> = [], identifierCharacters: Set<Character> = [],
        capitalizedAreTypes: Bool = false, isMarkup: Bool = false, linePrefixRules: [(String, SyntaxTokenKind)] = []
    ) {
        self.id = id
        self.name = name
        self.extensions = extensions
        self.fileNames = fileNames
        self.interpreters = interpreters
        self.lineComments = lineComments
        self.blockComments = blockComments
        self.nestedBlockComments = nestedBlockComments
        self.strings = strings.sorted { $0.open.count > $1.open.count }
        self.keywords = caseInsensitive ? Set(keywords.map { $0.lowercased() }) : keywords
        self.types = caseInsensitive ? Set(types.map { $0.lowercased() }) : types
        self.builtins = caseInsensitive ? Set(builtins.map { $0.lowercased() }) : builtins
        self.caseInsensitive = caseInsensitive
        self.attributePrefixes = attributePrefixes
        self.hasPreprocessor = hasPreprocessor
        self.variablePrefixes = variablePrefixes
        self.identifierCharacters = identifierCharacters
        self.capitalizedAreTypes = capitalizedAreTypes
        self.isMarkup = isMarkup
        self.linePrefixRules = linePrefixRules
    }

    public static func == (lhs: SyntaxLanguage, rhs: SyntaxLanguage) -> Bool { lhs.id == rhs.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// Plain text: no highlighting.
    public static let plainText = SyntaxLanguage(id: "plaintext", name: "Plain Text", strings: [])

    /// Whether the language highlights nothing.
    public var isPlainText: Bool { id == SyntaxLanguage.plainText.id }

    /// The name shown in the header: localized for plain text.
    public var displayName: String { isPlainText ? loc("preview.text.language.plainText") : name }
}

// MARK: - Detection

extension SyntaxLanguage {
    /// Every language of the highlighter.
    public static let all: [SyntaxLanguage] = SyntaxLanguageTable.languages

    /// The language with an identifier.
    public static func language(withID id: String) -> SyntaxLanguage? { all.first { $0.id == id } }

    /// Detects the language of a file from its name, type and first line (shebang).
    public static func detect(fileName: String, contentType: UTType? = nil, firstLine: String? = nil) -> SyntaxLanguage {
        let lowerName = fileName.lowercased()
        if let match = all.first(where: { $0.fileNames.contains(fileName) || $0.fileNames.contains(lowerName) }) { return match }
        let ext = (fileName as NSString).pathExtension.lowercased()
        if !ext.isEmpty, let match = all.first(where: { $0.extensions.contains(ext) }) { return match }
        if let firstLine, firstLine.hasPrefix("#!") {
            let parts = firstLine.dropFirst(2).split(whereSeparator: { $0 == " " || $0 == "/" }).map(String.init)
            let interpreter = parts.last { $0 != "env" && !$0.hasPrefix("-") } ?? ""
            let base = interpreter.trimmingCharacters(in: .decimalDigits.union(CharacterSet(charactersIn: ".")))
            if let match = all.first(where: { $0.interpreters.contains(interpreter) || $0.interpreters.contains(base) }) { return match }
        }
        if let contentType {
            let table: [(UTType, String)] = [
                (.swiftSource, "swift"), (.objectiveCPlusPlusSource, "objc"), (.objectiveCSource, "objc"), (.cPlusPlusSource, "cpp"),
                (.cSource, "c"), (.cHeader, "c"), (.pythonScript, "python"), (.rubyScript, "ruby"), (.perlScript, "perl"),
                (.phpScript, "php"), (.javaScript, "javascript"), (.shellScript, "shell"), (.json, "json"), (.html, "html"),
                (.xml, "xml"), (.yaml, "yaml"), (.assemblyLanguageSource, "asm"),
            ]
            if let match = table.first(where: { contentType.conforms(to: $0.0) }), let language = language(withID: match.1) { return language }
        }
        return .plainText
    }
}

// MARK: - The table

/// The language definitions (more than 40 of the most common languages).
enum SyntaxLanguageTable {
    private static func words(_ text: String) -> Set<String> { Set(text.split(separator: " ").map(String.init)) }

    static let cStrings = [SyntaxStringRule("\""), SyntaxStringRule("'")]
    static let cComments: [(String, String)] = [("/*", "*/")]
    static let cKeywords = "auto break case char const continue default do double else enum extern float for goto if inline int long register restrict return short signed sizeof static struct switch typedef union unsigned void volatile while _Bool _Complex _Atomic _Generic _Noreturn _Static_assert _Thread_local"
    static let cTypes = "size_t ssize_t int8_t int16_t int32_t int64_t uint8_t uint16_t uint32_t uint64_t intptr_t uintptr_t ptrdiff_t bool wchar_t FILE"
    static let cppKeywords = cKeywords + " alignas alignof and asm bool catch class concept consteval constexpr constinit const_cast co_await co_return co_yield decltype delete dynamic_cast explicit export false friend mutable namespace new noexcept not nullptr operator or override final private protected public reinterpret_cast requires static_assert static_cast template this thread_local throw true try typeid typename using virtual"

    static let languages: [SyntaxLanguage] = [
        SyntaxLanguage(
            id: "swift", name: "Swift", extensions: ["swift", "swiftinterface"], lineComments: ["//"], blockComments: cComments,
            nestedBlockComments: true, strings: [SyntaxStringRule("\"\"\"", multiline: true), SyntaxStringRule("\"")],
            keywords: words("actor associatedtype async await break case catch class continue default defer deinit do else enum extension fallthrough fileprivate final for func guard if import in indirect infix init inout internal is lazy let mutating nonisolated nonmutating open operator optional override package postfix precedencegroup prefix private protocol public repeat required rethrows return self Self some any static struct subscript super switch throw throws try typealias unowned var weak where while consuming borrowing sending isolated"),
            types: words("Int Int8 Int16 Int32 Int64 UInt UInt8 UInt16 UInt32 UInt64 Double Float CGFloat String Character Bool Array Dictionary Set Optional Result Never Void Any AnyObject Error Sendable Equatable Hashable Codable Comparable Identifiable"),
            builtins: words("true false nil print debugPrint fatalError precondition assert min max abs zip stride"),
            attributePrefixes: ["@", "#"], capitalizedAreTypes: true
        ),
        SyntaxLanguage(
            id: "objc", name: "Objective-C", extensions: ["m", "mm"], lineComments: ["//"], blockComments: cComments, strings: [SyntaxStringRule("@\""), SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words(cKeywords + " id self super nil Nil YES NO SEL BOOL instancetype nonnull nullable atomic nonatomic strong weak copy assign readonly readwrite"),
            types: words(cTypes + " NSString NSArray NSDictionary NSNumber NSObject NSInteger NSUInteger CGFloat"),
            builtins: words("NULL NSLog"), attributePrefixes: ["@"], hasPreprocessor: true, capitalizedAreTypes: true
        ),
        SyntaxLanguage(
            id: "c", name: "C", extensions: ["c", "h"], lineComments: ["//"], blockComments: cComments, strings: cStrings,
            keywords: words(cKeywords), types: words(cTypes), builtins: words("NULL true false printf malloc free"), hasPreprocessor: true
        ),
        SyntaxLanguage(
            id: "cpp", name: "C++", extensions: ["cpp", "cc", "cxx", "c++", "hpp", "hh", "hxx", "h++", "ipp", "tpp", "cppm"],
            lineComments: ["//"], blockComments: cComments, strings: [SyntaxStringRule("R\"(", ")\"", escape: nil, multiline: true)] + cStrings,
            keywords: words(cppKeywords), types: words(cTypes + " std string vector map set unordered_map shared_ptr unique_ptr optional"),
            builtins: words("NULL"), hasPreprocessor: true
        ),
        SyntaxLanguage(
            id: "csharp", name: "C#", extensions: ["cs", "csx"], lineComments: ["//"], blockComments: cComments,
            strings: [SyntaxStringRule("@\"", "\"", escape: nil, multiline: true), SyntaxStringRule("$\""), SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("abstract as base break case catch checked class const continue default delegate do else enum event explicit extern finally fixed for foreach goto if implicit in interface internal is lock namespace new operator out override params private protected public readonly record ref return sealed sizeof stackalloc static struct switch this throw try typeof unchecked unsafe using virtual volatile while async await var dynamic yield get set init value where when"),
            types: words("bool byte sbyte char decimal double float int uint long ulong short ushort object string void nint nuint"),
            builtins: words("true false null"), attributePrefixes: [], hasPreprocessor: true, capitalizedAreTypes: true
        ),
        SyntaxLanguage(
            id: "java", name: "Java", extensions: ["java"], lineComments: ["//"], blockComments: cComments,
            strings: [SyntaxStringRule("\"\"\"", multiline: true), SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("abstract assert break case catch class const continue default do else enum extends final finally for goto if implements import instanceof interface native new package private protected public return static strictfp super switch synchronized this throw throws transient try var volatile while record sealed permits yield"),
            types: words("boolean byte char double float int long short void String Object Integer Long Double Boolean List Map Set"),
            builtins: words("true false null"), attributePrefixes: ["@"], capitalizedAreTypes: true
        ),
        SyntaxLanguage(
            id: "kotlin", name: "Kotlin", extensions: ["kt", "kts"], lineComments: ["//"], blockComments: cComments, nestedBlockComments: true,
            strings: [SyntaxStringRule("\"\"\"", multiline: true), SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("abstract annotation as break by catch class companion const constructor continue crossinline data do else enum expect external final finally for fun get if import in infix init inline inner interface internal is lateinit noinline object open operator out override package private protected public reified return sealed set super suspend tailrec this throw try typealias val var vararg when where while"),
            types: words("Int Long Short Byte Double Float Boolean Char String Unit Any Nothing List Map Set Array"),
            builtins: words("true false null println"), attributePrefixes: ["@"], capitalizedAreTypes: true
        ),
        SyntaxLanguage(
            id: "scala", name: "Scala", extensions: ["scala", "sc"], lineComments: ["//"], blockComments: cComments, nestedBlockComments: true,
            strings: [SyntaxStringRule("\"\"\"", multiline: true), SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("abstract case catch class def do else extends final finally for forSome given if implicit import lazy match new object override package private protected return sealed super this throw trait try type val var while with yield enum then using extension export"),
            types: words("Int Long Double Float Boolean Char String Unit Any AnyRef Nothing Option List Map Seq"),
            builtins: words("true false null println"), attributePrefixes: ["@"], capitalizedAreTypes: true
        ),
        SyntaxLanguage(
            id: "groovy", name: "Groovy", extensions: ["groovy", "gradle", "gvy"], fileNames: ["Jenkinsfile"], interpreters: ["groovy"],
            lineComments: ["//"], blockComments: cComments,
            strings: [SyntaxStringRule("'''", multiline: true), SyntaxStringRule("\"\"\"", multiline: true), SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("abstract as assert break case catch class def default do else enum extends final finally for if implements import in instanceof interface new package private protected public return static super switch this throw throws trait try var while"),
            types: words("int long double float boolean char void String Object List Map"), builtins: words("true false null println"),
            attributePrefixes: ["@"], capitalizedAreTypes: true
        ),
        SyntaxLanguage(
            id: "go", name: "Go", extensions: ["go"], lineComments: ["//"], blockComments: cComments,
            strings: [SyntaxStringRule("`", escape: nil, multiline: true), SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("break case chan const continue default defer else fallthrough for func go goto if import interface map package range return select struct switch type var"),
            types: words("bool byte complex64 complex128 error float32 float64 int int8 int16 int32 int64 rune string uint uint8 uint16 uint32 uint64 uintptr any comparable"),
            builtins: words("true false nil iota append cap close copy delete len make new panic print println recover")
        ),
        SyntaxLanguage(
            id: "rust", name: "Rust", extensions: ["rs"], lineComments: ["//"], blockComments: cComments, nestedBlockComments: true,
            strings: [SyntaxStringRule("r#\"", "\"#", escape: nil, multiline: true), SyntaxStringRule("b\""), SyntaxStringRule("\"", multiline: true)],
            keywords: words("as async await break const continue crate dyn else enum extern fn for if impl in let loop match mod move mut pub ref return self Self static struct super trait type union unsafe use where while macro_rules"),
            types: words("bool char f32 f64 i8 i16 i32 i64 i128 isize str u8 u16 u32 u64 u128 usize String Vec Option Result Box Rc Arc HashMap"),
            builtins: words("true false Some None Ok Err println print format vec panic"), attributePrefixes: ["#"], capitalizedAreTypes: true
        ),
        SyntaxLanguage(
            id: "dart", name: "Dart", extensions: ["dart"], lineComments: ["//"], blockComments: cComments,
            strings: [SyntaxStringRule("'''", multiline: true), SyntaxStringRule("\"\"\"", multiline: true), SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("abstract as assert async await base break case catch class const continue covariant default deferred do dynamic else enum export extends extension external factory final finally for get hide if implements import in interface is late library mixin new on operator part required rethrow return sealed set show static super switch sync this throw try typedef var void when while with yield"),
            types: words("int double num bool String List Map Set Future Stream Object dynamic"), builtins: words("true false null print"),
            attributePrefixes: ["@"], capitalizedAreTypes: true
        ),
        SyntaxLanguage(
            id: "javascript", name: "JavaScript", extensions: ["js", "mjs", "cjs", "jsx"], interpreters: ["node", "deno", "bun"],
            lineComments: ["//"], blockComments: cComments,
            strings: [SyntaxStringRule("`", multiline: true), SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("async await break case catch class const continue debugger default delete do else export extends finally for from function get if import in instanceof let new of return set static super switch this throw try typeof var void while with yield"),
            types: words("Array Object String Number Boolean Promise Map Set Date RegExp Error Symbol BigInt"),
            builtins: words("true false null undefined NaN Infinity console window document globalThis"), variablePrefixes: [], identifierCharacters: ["$"]
        ),
        SyntaxLanguage(
            id: "typescript", name: "TypeScript", extensions: ["ts", "tsx", "mts", "cts"], lineComments: ["//"], blockComments: cComments,
            strings: [SyntaxStringRule("`", multiline: true), SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("abstract as asserts async await break case catch class const continue debugger declare default delete do else enum export extends finally for from function get if implements import in infer instanceof interface is keyof let module namespace new of override private protected public readonly return satisfies set static super switch this throw try type typeof var void while with yield"),
            types: words("any boolean never number object string symbol unknown bigint void Array Promise Record Partial Readonly Map Set"),
            builtins: words("true false null undefined console"), attributePrefixes: ["@"], identifierCharacters: ["$"], capitalizedAreTypes: true
        ),
        SyntaxLanguage(
            id: "json", name: "JSON", extensions: ["json", "jsonc", "json5", "geojson", "webmanifest", "har"],
            fileNames: [".babelrc", ".eslintrc", "composer.lock"], lineComments: ["//"], blockComments: cComments,
            strings: [SyntaxStringRule("\"")], builtins: words("true false null")
        ),
        SyntaxLanguage(
            id: "python", name: "Python", extensions: ["py", "pyw", "pyi", "pyx"], fileNames: ["SConstruct", "SConscript"],
            interpreters: ["python", "python2", "python3", "pypy"], lineComments: ["#"],
            strings: [SyntaxStringRule("\"\"\"", multiline: true), SyntaxStringRule("'''", multiline: true), SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("and as assert async await break class continue def del elif else except finally for from global if import in is lambda nonlocal not or pass raise return try while with yield match case type"),
            types: words("int float str bool list dict set tuple bytes object complex frozenset"),
            builtins: words("True False None self cls print len range open super isinstance enumerate zip map filter sorted"), attributePrefixes: ["@"]
        ),
        SyntaxLanguage(
            id: "ruby", name: "Ruby", extensions: ["rb", "rake", "gemspec", "ru", "erb"], fileNames: ["Gemfile", "Rakefile", "Podfile", "Vagrantfile", "Brewfile", "Fastfile"],
            interpreters: ["ruby"], lineComments: ["#"], blockComments: [("=begin", "=end")],
            strings: [SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("alias and begin break case class def defined? do else elsif end ensure for if in module next not or redo rescue retry return self super then undef unless until when while yield require require_relative attr_accessor attr_reader attr_writer private protected public lambda proc"),
            builtins: words("true false nil puts print p raise"), variablePrefixes: ["@", "$"], capitalizedAreTypes: true
        ),
        SyntaxLanguage(
            id: "perl", name: "Perl", extensions: ["pl", "pm", "t", "pod"], interpreters: ["perl"], lineComments: ["#"],
            strings: [SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("my our local sub if elsif else unless while until for foreach do last next redo return use no package require BEGIN END and or not eq ne lt gt le ge cmp qw"),
            builtins: words("print printf die warn open close shift push pop chomp split join"), variablePrefixes: ["$", "@", "%"]
        ),
        SyntaxLanguage(
            id: "php", name: "PHP", extensions: ["php", "phtml", "php8"], interpreters: ["php"], lineComments: ["//", "#"], blockComments: cComments,
            strings: [SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("abstract and array as break callable case catch class clone const continue declare default do echo else elseif empty enddeclare endfor endforeach endif endswitch endwhile enum extends final finally fn for foreach function global goto if implements include include_once instanceof insteadof interface isset list match namespace new or print private protected public readonly require require_once return static switch throw trait try unset use var while xor yield"),
            types: words("int float string bool array object mixed void iterable"), builtins: words("true false null TRUE FALSE NULL"),
            caseInsensitive: false, variablePrefixes: ["$"]
        ),
        SyntaxLanguage(
            id: "lua", name: "Lua", extensions: ["lua"], interpreters: ["lua", "luajit"], lineComments: ["--"], blockComments: [("--[[", "]]")],
            strings: [SyntaxStringRule("[[", "]]", escape: nil, multiline: true), SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("and break do else elseif end for function goto if in local not or repeat return then until while"),
            builtins: words("true false nil print pairs ipairs require table string math")
        ),
        SyntaxLanguage(
            id: "r", name: "R", extensions: ["r", "rmd"], interpreters: ["Rscript"], lineComments: ["#"], strings: [SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("if else repeat while function for in next break return library require"),
            builtins: words("TRUE FALSE NULL NA NaN Inf c list data.frame print")
        ),
        SyntaxLanguage(
            id: "julia", name: "Julia", extensions: ["jl"], interpreters: ["julia"], lineComments: ["#"], blockComments: [("#=", "=#")], nestedBlockComments: true,
            strings: [SyntaxStringRule("\"\"\"", multiline: true), SyntaxStringRule("\"")],
            keywords: words("abstract baremodule begin break catch const continue do else elseif end export finally for function global if import let local macro module mutable primitive quote return struct try type using where while"),
            types: words("Int Int64 Float64 String Bool Char Vector Matrix Array Dict Any Nothing"), builtins: words("true false nothing println"),
            attributePrefixes: ["@"], capitalizedAreTypes: true
        ),
        SyntaxLanguage(
            id: "shell", name: "Shell", extensions: ["sh", "bash", "zsh", "ksh", "fish", "command", "tool"],
            fileNames: [".bashrc", ".bash_profile", ".zshrc", ".zprofile", ".zshenv", ".profile", ".bash_logout", "PKGBUILD"],
            interpreters: ["sh", "bash", "zsh", "ksh", "dash", "fish"], lineComments: ["#"],
            strings: [SyntaxStringRule("\"", multiline: true), SyntaxStringRule("'", escape: nil, multiline: true)],
            keywords: words("if then else elif fi case esac for select while until do done in function time coproc return exit break continue local export readonly declare typeset unset shift source alias"),
            builtins: words("echo printf cd pwd test read eval exec set trap true false"), variablePrefixes: ["$"], identifierCharacters: ["-"]
        ),
        SyntaxLanguage(
            id: "powershell", name: "PowerShell", extensions: ["ps1", "psm1", "psd1"], interpreters: ["pwsh", "powershell"], lineComments: ["#"],
            blockComments: [("<#", "#>")], strings: [SyntaxStringRule("\"", escape: "`", multiline: true), SyntaxStringRule("'", escape: nil)],
            keywords: words("begin break catch class continue data define do dynamicparam else elseif end enum exit filter finally for foreach from function hidden if in param process return static switch throw trap try until using var while"),
            builtins: words("$true $false $null Write-Host Write-Output Get-ChildItem"), caseInsensitive: true, variablePrefixes: ["$"], identifierCharacters: ["-"]
        ),
        SyntaxLanguage(
            id: "batch", name: "Batch", extensions: ["bat", "cmd"], lineComments: ["rem ", "REM ", "::"], strings: [SyntaxStringRule("\"")],
            keywords: words("echo set if else goto call exit for in do not exist defined errorlevel setlocal endlocal pushd popd shift start"),
            caseInsensitive: true, variablePrefixes: ["%"]
        ),
        SyntaxLanguage(
            id: "sql", name: "SQL", extensions: ["sql", "ddl", "dml", "psql", "mysql"], lineComments: ["--", "#"], blockComments: cComments,
            strings: [SyntaxStringRule("'", escape: nil), SyntaxStringRule("\"", escape: nil)],
            keywords: words("select from where insert into values update set delete create alter drop table view index trigger procedure function database schema primary key foreign references not null unique default check and or in is like between join inner left right outer full cross on group by order having limit offset union all distinct as case when then else end begin commit rollback transaction grant revoke with returning exists if replace"),
            types: words("int integer bigint smallint tinyint decimal numeric real float double varchar char text date time timestamp boolean blob json uuid serial"),
            builtins: words("true false null count sum avg min max coalesce now"), caseInsensitive: true
        ),
        SyntaxLanguage(
            id: "html", name: "HTML", extensions: ["html", "htm", "xhtml", "shtml", "vue", "svelte"], blockComments: [("<!--", "-->")],
            strings: [SyntaxStringRule("\"", escape: nil, multiline: true), SyntaxStringRule("'", escape: nil, multiline: true)], isMarkup: true
        ),
        SyntaxLanguage(
            id: "xml", name: "XML", extensions: ["xml", "plist", "svg", "xsd", "xsl", "xslt", "rss", "atom", "xib", "storyboard", "entitlements", "csproj", "vcxproj", "fsproj", "resx", "xaml", "wsdl", "kml", "gpx", "opml", "sdef", "strings.xml", "xliff", "xlf", "pom", "nuspec"],
            blockComments: [("<!--", "-->"), ("<![CDATA[", "]]>")],
            strings: [SyntaxStringRule("\"", escape: nil, multiline: true), SyntaxStringRule("'", escape: nil, multiline: true)], isMarkup: true
        ),
        SyntaxLanguage(
            id: "css", name: "CSS", extensions: ["css"], blockComments: cComments, strings: [SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("important media import supports keyframes font-face charset namespace page layer container"),
            builtins: words("inherit initial unset none auto transparent currentColor"), attributePrefixes: ["@"], identifierCharacters: ["-"]
        ),
        SyntaxLanguage(
            id: "scss", name: "SCSS", extensions: ["scss", "sass"], lineComments: ["//"], blockComments: cComments, strings: [SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("import use forward mixin include extend if else each for while function return media"),
            builtins: words("inherit initial unset none auto"), attributePrefixes: ["@"], variablePrefixes: ["$"], identifierCharacters: ["-"]
        ),
        SyntaxLanguage(
            id: "less", name: "Less", extensions: ["less"], lineComments: ["//"], blockComments: cComments, strings: [SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("import media when"), builtins: words("inherit initial none auto"), attributePrefixes: ["@"], identifierCharacters: ["-"]
        ),
        SyntaxLanguage(
            id: "yaml", name: "YAML", extensions: ["yaml", "yml"], fileNames: [".clang-format", ".travis.yml"], lineComments: ["#"],
            strings: [SyntaxStringRule("\""), SyntaxStringRule("'", escape: nil)], builtins: words("true false null yes no on off ~"),
            attributePrefixes: ["&", "*", "!"], identifierCharacters: ["-"]
        ),
        SyntaxLanguage(
            id: "toml", name: "TOML", extensions: ["toml"], fileNames: ["Cargo.lock", "Pipfile"], lineComments: ["#"],
            strings: [SyntaxStringRule("\"\"\"", multiline: true), SyntaxStringRule("'''", escape: nil, multiline: true), SyntaxStringRule("\""), SyntaxStringRule("'", escape: nil)],
            builtins: words("true false"), identifierCharacters: ["-"]
        ),
        SyntaxLanguage(
            id: "ini", name: "INI", extensions: ["ini", "cfg", "conf", "properties", "desktop", "editorconfig", "gitconfig", "env", "reg", "inf"],
            fileNames: [".editorconfig", ".gitconfig", ".gitattributes", ".env", ".npmrc", "config"], lineComments: [";", "#"],
            strings: [SyntaxStringRule("\"")], builtins: words("true false yes no on off"), identifierCharacters: ["-", "."]
        ),
        SyntaxLanguage(
            id: "makefile", name: "Makefile", extensions: ["mk", "mak", "make"], fileNames: ["Makefile", "makefile", "GNUmakefile", "BSDmakefile"],
            lineComments: ["#"], strings: [SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("ifeq ifneq ifdef ifndef else endif include define endef export unexport override vpath .PHONY"),
            variablePrefixes: ["$"], identifierCharacters: ["-", "."]
        ),
        SyntaxLanguage(
            id: "dockerfile", name: "Dockerfile", extensions: ["dockerfile"], fileNames: ["Dockerfile", "Containerfile", "dockerfile"],
            lineComments: ["#"], strings: [SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("FROM RUN CMD LABEL MAINTAINER EXPOSE ENV ADD COPY ENTRYPOINT VOLUME USER WORKDIR ARG ONBUILD STOPSIGNAL HEALTHCHECK SHELL AS"),
            caseInsensitive: true, variablePrefixes: ["$"]
        ),
        SyntaxLanguage(
            id: "cmake", name: "CMake", extensions: ["cmake"], fileNames: ["CMakeLists.txt"], lineComments: ["#"], blockComments: [("#[[", "]]")],
            strings: [SyntaxStringRule("\"", multiline: true)],
            keywords: words("if elseif else endif foreach endforeach while endwhile function endfunction macro endmacro set unset option project add_executable add_library target_link_libraries target_include_directories find_package include message cmake_minimum_required install add_subdirectory"),
            builtins: words("ON OFF TRUE FALSE"), caseInsensitive: true, variablePrefixes: ["$"]
        ),
        SyntaxLanguage(
            id: "haskell", name: "Haskell", extensions: ["hs", "lhs"], interpreters: ["runhaskell"], lineComments: ["--"], blockComments: [("{-", "-}")],
            nestedBlockComments: true, strings: [SyntaxStringRule("\"")],
            keywords: words("case class data default deriving do else foreign if import in infix infixl infixr instance let module newtype of then type where forall qualified as hiding"),
            types: words("Int Integer Float Double Char String Bool Maybe Either IO"), builtins: words("True False Nothing Just Left Right"),
            capitalizedAreTypes: true
        ),
        SyntaxLanguage(
            id: "elixir", name: "Elixir", extensions: ["ex", "exs"], interpreters: ["elixir"], lineComments: ["#"],
            strings: [SyntaxStringRule("\"\"\"", multiline: true), SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("after alias and case catch cond def defimpl defmacro defmodule defp defprotocol defstruct do else end fn for if import in not or quote raise receive require rescue try unless unquote use when with"),
            builtins: words("true false nil"), attributePrefixes: ["@", ":"], capitalizedAreTypes: true
        ),
        SyntaxLanguage(
            id: "erlang", name: "Erlang", extensions: ["erl", "hrl"], interpreters: ["escript"], lineComments: ["%"], strings: [SyntaxStringRule("\"")],
            keywords: words("after and andalso band begin bnot bor bsl bsr bxor case catch cond div end fun if let not of or orelse receive rem try when xor module export import record define"),
            builtins: words("true false undefined ok error"), attributePrefixes: ["-"]
        ),
        SyntaxLanguage(
            id: "clojure", name: "Clojure", extensions: ["clj", "cljs", "cljc", "edn"], lineComments: [";"], strings: [SyntaxStringRule("\"", multiline: true)],
            keywords: words("def defn defmacro defn- fn let if do when cond case loop recur ns require import try catch finally throw quote"),
            builtins: words("true false nil"), attributePrefixes: [":"], identifierCharacters: ["-", "?", "!", "*", ">", "<"]
        ),
        SyntaxLanguage(
            id: "lisp", name: "Lisp", extensions: ["lisp", "lsp", "el", "scm", "ss", "rkt", "cl"], interpreters: ["racket", "guile", "sbcl"],
            lineComments: [";"], blockComments: [("#|", "|#")], nestedBlockComments: true, strings: [SyntaxStringRule("\"", multiline: true)],
            keywords: words("define defun defmacro defvar defparameter lambda let let* if cond when unless progn setq setf loop do case quote begin"),
            builtins: words("t nil #t #f"), attributePrefixes: [":"], identifierCharacters: ["-", "?", "!", "*", ">", "<"]
        ),
        SyntaxLanguage(
            id: "fsharp", name: "F#", extensions: ["fs", "fsi", "fsx"], lineComments: ["//"], blockComments: [("(*", "*)")], nestedBlockComments: true,
            strings: [SyntaxStringRule("\"\"\"", escape: nil, multiline: true), SyntaxStringRule("\"")],
            keywords: words("abstract and as assert base begin class default delegate do done downcast downto elif else end exception extern false finally for fun function global if in inherit inline interface internal lazy let match member module mutable namespace new not null of open or override private public rec return static struct then to true try type upcast use val void when while with yield"),
            types: words("int float string bool char unit list option seq array"), capitalizedAreTypes: true
        ),
        SyntaxLanguage(
            id: "ocaml", name: "OCaml", extensions: ["ml", "mli"], interpreters: ["ocaml"], blockComments: [("(*", "*)")], nestedBlockComments: true,
            strings: [SyntaxStringRule("\"")],
            keywords: words("and as assert begin class constraint do done downto else end exception external for fun function functor if in include inherit initializer lazy let match method module mutable new object of open or private rec sig struct then to try type val virtual when while with"),
            types: words("int float string bool char unit list option array"), builtins: words("true false"), capitalizedAreTypes: true
        ),
        SyntaxLanguage(
            id: "vb", name: "Visual Basic", extensions: ["vb", "vbs", "bas", "vba"], lineComments: ["'", "REM "],
            strings: [SyntaxStringRule("\"", escape: nil)],
            keywords: words("addhandler and andalso as byref byval call case catch class const continue declare default dim do each else elseif end enum erase error event exit finally for friend function get handles if implements imports in inherits interface is loop me module mustinherit mustoverride mybase namespace new next not nothing of on option optional or orelse overloads overridable overrides paramarray private property protected public raiseevent readonly redim resume return select set shared static step stop structure sub then throw to try typeof until using when while with withevents"),
            types: words("boolean byte char date decimal double integer long object short single string"), builtins: words("true false nothing"),
            caseInsensitive: true
        ),
        SyntaxLanguage(
            id: "asm", name: "Assembly", extensions: ["s", "asm", "nasm", "inc"], lineComments: [";", "#", "//"], blockComments: cComments,
            strings: [SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("mov add sub mul div inc dec cmp jmp je jne jz jnz jg jl call ret push pop lea and or xor not shl shr nop ldr str b bl bx cbz cbnz stp ldp adrp syscall int"),
            caseInsensitive: true, attributePrefixes: ["."], variablePrefixes: ["%"]
        ),
        SyntaxLanguage(
            id: "diff", name: "Diff", extensions: ["diff", "patch"], strings: [],
            linePrefixRules: [("+++", .keyword), ("---", .keyword), ("@@", .attribute), ("+", .string), ("-", .preprocessor), ("diff ", .keyword), ("index ", .comment)]
        ),
        SyntaxLanguage(
            id: "graphql", name: "GraphQL", extensions: ["graphql", "gql"], lineComments: ["#"], strings: [SyntaxStringRule("\"\"\"", multiline: true), SyntaxStringRule("\"")],
            keywords: words("query mutation subscription fragment on type interface union enum input scalar schema extend directive implements"),
            types: words("Int Float String Boolean ID"), builtins: words("true false null"), attributePrefixes: ["@"], variablePrefixes: ["$"]
        ),
        SyntaxLanguage(
            id: "protobuf", name: "Protocol Buffers", extensions: ["proto"], lineComments: ["//"], blockComments: cComments, strings: [SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("syntax package import option message enum service rpc returns repeated optional required oneof map reserved extend stream"),
            types: words("double float int32 int64 uint32 uint64 sint32 sint64 fixed32 fixed64 sfixed32 sfixed64 bool string bytes"), builtins: words("true false")
        ),
        SyntaxLanguage(
            id: "hcl", name: "HCL", extensions: ["tf", "tfvars", "hcl", "nomad"], lineComments: ["#", "//"], blockComments: cComments,
            strings: [SyntaxStringRule("\"")], keywords: words("resource data variable output module provider locals terraform for in if"),
            builtins: words("true false null"), identifierCharacters: ["-"]
        ),
        SyntaxLanguage(
            id: "zig", name: "Zig", extensions: ["zig"], lineComments: ["//"], strings: [SyntaxStringRule("\""), SyntaxStringRule("'")],
            keywords: words("addrspace align allowzero and anyframe anytype asm async await break callconv catch comptime const continue defer else enum errdefer error export extern fn for if inline linksection noalias noinline nosuspend opaque or orelse packed pub resume return struct suspend switch test threadlocal try union unreachable usingnamespace var volatile while"),
            types: words("i8 i16 i32 i64 u8 u16 u32 u64 isize usize f16 f32 f64 bool void type anyerror"), builtins: words("true false null undefined"),
            attributePrefixes: ["@"]
        ),
        SyntaxLanguage(
            id: "latex", name: "LaTeX", extensions: ["tex", "sty", "cls", "bib", "ltx"], lineComments: ["%"], strings: [],
            attributePrefixes: ["\\"]
        ),
        SyntaxLanguage(
            id: "markdown", name: "Markdown", extensions: ["md", "markdown", "mdown", "mkd", "mdx"], strings: [SyntaxStringRule("`", escape: nil)],
            linePrefixRules: [("#", .keyword), (">", .comment), ("```", .string), ("- ", .attribute), ("* ", .attribute)]
        ),
        SyntaxLanguage(
            id: "vim", name: "Vim Script", extensions: ["vim"], fileNames: [".vimrc", "_vimrc", ".gvimrc"], lineComments: ["\""], strings: [SyntaxStringRule("'", escape: nil)],
            keywords: words("if else elseif endif for endfor while endwhile function endfunction let set map nnoremap inoremap vnoremap autocmd augroup call return syntax highlight")
        ),
        SyntaxLanguage(
            id: "nix", name: "Nix", extensions: ["nix"], lineComments: ["#"], blockComments: cComments, strings: [SyntaxStringRule("''", escape: nil, multiline: true), SyntaxStringRule("\"")],
            keywords: words("let in with rec inherit if then else assert import"), builtins: words("true false null")
        ),
        SyntaxLanguage(
            id: "gcode", name: "G-code", extensions: ["gcode", "gco", "nc", "ngc"], lineComments: [";"], blockComments: [("(", ")")], strings: [],
            caseInsensitive: true, attributePrefixes: ["G", "M", "T"]
        ),
    ]
}
