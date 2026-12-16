import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerStores

/// `SearchMSImporter` (SRCH-091): Windows `.search-ms` files.
struct SearchMSImporterTests {
    static let home = URL(fileURLWithPath: "/Users/alex", isDirectory: true)

    static let documentsSearch = """
    <?xml version="1.0"?>
    <persistedQuery version="1.0">
      <viewInfo viewMode="details" iconSize="16" stackIconSize="0" displayName="Budget reports" autoListFlags="0">
        <visibleColumns>
          <column viewField="System.ItemNameDisplay"/>
          <column viewField="System.DateModified"/>
          <column viewField="System.Size"/>
          <column viewField="System.Unknown.Thing"/>
        </visibleColumns>
        <sortList>
          <sort viewField="System.DateModified" direction="descending"/>
          <sort viewField="System.ItemNameDisplay" direction="ascending"/>
        </sortList>
        <groupBy viewField="System.Kind" direction="descending"/>
      </viewInfo>
      <query>
        <conditions>
          <condition type="andCondition">
            <condition type="leafCondition" property="System.FileName" propertyType="string" operator="wordmatch" value="budget" valuetype="System.StructuredQueryType.String" locale="en-US"/>
            <condition type="leafCondition" property="System.Size" propertyType="uint64" operator="greaterthan" value="1048576"/>
          </condition>
        </conditions>
        <kindList>
          <kind name="document"/>
        </kindList>
        <scope>
          <include path="C:\\Users\\alex\\Documents" knownFolder="{FDD39AD0-238F-46AF-ADB4-6C85480369C7}"/>
        </scope>
      </query>
    </persistedQuery>
    """

    @Test func knownFolderKindListConditionsAndSortImport() throws {
        let result = try SearchMSImporter.parse(Data(Self.documentsSearch.utf8), homeDirectory: Self.home)
        #expect(result.displayName == "Budget reports")
        #expect(result.scopes == [.folder(Self.home.appendingPathComponent("Documents", isDirectory: true).standardizedFileURL, includesSubfolders: true)])
        #expect(result.query == "kind:document (filename:budget AND size:>1048576)")
        #expect(result.layout == .details)
        #expect(result.iconSize == 16)
        #expect(result.columns == [.name, .dateModified, .size])
        #expect(result.sort == [ExplorerCore.SortDescriptor(key: .dateModified, ascending: false), ExplorerCore.SortDescriptor(key: .name, ascending: true)])
        #expect(result.groupBy == .kind)
        #expect(result.groupAscending == false)
        #expect(result.unmappedProperties == ["System.Unknown.Thing"])
        let request = try #require(result.request())
        #expect(request.scope == .folder(Self.home.appendingPathComponent("Documents", isDirectory: true).standardizedFileURL))
        #expect(request.options.includesSubfolders)
        #expect(request.query == result.query)
    }

    @Test func viewPresetAppliesLayoutColumnsSortAndGrouping() throws {
        let result = try SearchMSImporter.parse(Data(Self.documentsSearch.utf8), homeDirectory: Self.home)
        let base = try #require(FolderTemplates.builtInPreset(for: .searchResults))
        let preset = result.viewPreset(base: base)
        #expect(preset.layout == .details)
        #expect(preset.columns.map(\.key) == [.name, .dateModified, .size])
        #expect(preset.sort.first == ExplorerCore.SortDescriptor(key: .dateModified, ascending: false))
        #expect(preset.groupBy == .kind)
        #expect(preset.showsSortIndicator)
    }

    @Test func drivePathsNeedAFolderChoiceWithTheLocalizedPrompt() throws {
        let xml = """
        <persistedQuery version="1.0"><query><scope><include path="C:\\Projects" nonRecursive="true"/></scope></query></persistedQuery>
        """
        let result = try SearchMSImporter.parse(Data(xml.utf8), homeDirectory: Self.home)
        #expect(result.scopes == [.needsFolderChoice(windowsPath: #"C:\Projects"#, includesSubfolders: false)])
        #expect(result.pathsNeedingFolderChoice == [#"C:\Projects"#])
        #expect(result.request() == nil)
        let chosen = URL(fileURLWithPath: "/Users/alex/Code", isDirectory: true)
        let request = try #require(result.request(choices: [#"C:\Projects"#: chosen]))
        #expect(request.scope == .folder(chosen))
        #expect(!request.options.includesSubfolders)
        #expect(LocalizationOverride.withLanguage("en") { SearchMSImport.folderChoicePrompt(for: #"C:\Projects"#) } == "Choose the folder to search for “C:\\Projects”")
        #expect(LocalizationOverride.withLanguage("de") { SearchMSImport.folderChoicePrompt(for: #"C:\Projects"#) } == "Wähle den Ordner, der für „C:\\Projects“ durchsucht werden soll")
    }

    @Test(arguments: [
        ("{FDD39AD0-238F-46AF-ADB4-6C85480369C7}", "Documents"),
        ("{374DE290-123F-4565-9164-39C4925E467B}", "Downloads"),
        ("{B4BFCC3A-DB2C-424C-B029-7FE99A87C641}", "Desktop"),
        ("{33E28130-4E1E-4676-835A-98395C3BC3BB}", "Pictures"),
        ("{4BD8D571-6D19-48D3-BE97-422220080E43}", "Music"),
        ("{18989B1D-99B5-455B-841C-AB7C74E4DDFC}", "Movies"),
        ("5E6C858F-0E22-4760-9AFE-EA3317B67173", ""),
    ])
    func knownFoldersMapToMacFolders(_ guid: String, _ folder: String) throws {
        let xml = #"<persistedQuery version="1.0"><query><scope><include knownFolder="\#(guid)"/></scope></query></persistedQuery>"#
        let result = try SearchMSImporter.parse(Data(xml.utf8), homeDirectory: Self.home)
        let expected = (folder.isEmpty ? Self.home : Self.home.appendingPathComponent(folder, isDirectory: true)).standardizedFileURL
        #expect(result.scopes == [.folder(expected, includesSubfolders: true)])
    }

    @Test func unknownKnownFoldersNeedAChoice() throws {
        let xml = #"<persistedQuery version="1.0"><query><scope><include knownFolder="{00000000-0000-0000-0000-000000000000}"/></scope></query></persistedQuery>"#
        let result = try SearchMSImporter.parse(Data(xml.utf8), homeDirectory: Self.home)
        #expect(result.pathsNeedingFolderChoice == ["{00000000-0000-0000-0000-000000000000}"])
    }

    @Test func orNotAndOperatorsBecomeAQS() throws {
        let xml = """
        <persistedQuery version="1.0"><query><conditions>
          <condition type="orCondition">
            <condition type="leafCondition" property="System.FileExtension" operator="equal" value=".pdf"/>
            <condition type="notCondition">
              <condition type="leafCondition" property="System.Author" operator="valuecontains" value="Alex Smith"/>
            </condition>
            <condition type="leafCondition" property="System.Size" operator="lessthanorequalto" value="100"/>
            <condition type="leafCondition" property="System.Custom.Field" operator="startswith" value="abc"/>
            <condition type="leafCondition" property="" operator="wordmatch" value="free text"/>
          </condition>
        </conditions><kindList><kind name="item"/></kindList></query></persistedQuery>
        """
        let result = try SearchMSImporter.parse(Data(xml.utf8), homeDirectory: Self.home)
        #expect(result.query == #"(ext:=.pdf OR NOT author:~="Alex Smith" OR size:<=100 OR System.Custom.Field:~<abc OR "free text")"#)
        #expect(result.unmappedProperties == ["System.Custom.Field"])
        #expect(result.request()?.scope == .thisMac)
    }

    @Test func operatorNamesMapToAQSOperators() {
        let expected: [String: String] = [
            "equal": "=", "COP_EQUAL": "=", "notequal": "<>", "lessthan": "<", "greaterthan": ">",
            "lessthanorequal": "<=", "greaterthanorequal": ">=", "valuestartswith": "~<", "valueendswith": "~>",
            "valuecontains": "~=", "imatches": "~=", "valuenotcontains": "~!", "doswildcards": "~", "wordequal": "$=",
            "wordmatch": "", "": "",
        ]
        for (name, symbol) in expected { #expect(SearchMSImporter.aqsOperator(name) == symbol, "\(name)") }
    }

    @Test func viewModesMapToLayouts() {
        #expect(SearchMSImporter.layout(forViewMode: "details") == .details)
        #expect(SearchMSImporter.layout(forViewMode: "icons") == .largeIcons)
        #expect(SearchMSImporter.layout(forViewMode: "tiles") == .tiles)
        #expect(SearchMSImporter.layout(forViewMode: "content") == .content)
        #expect(SearchMSImporter.layout(forViewMode: "list") == .list)
        #expect(SearchMSImporter.layout(forViewMode: "weird") == nil)
    }

    @Test func clsidScopesBecomeLocationsAndPOSIXPathsFolders() throws {
        let xml = """
        <persistedQuery version="1.0"><query><scope>
          <include path="::{20D04FE0-3AEA-1069-A2D8-08002B30309D}"/>
          <include path="/Volumes/Data/Shared"/>
          <exclude path="C:\\Windows"/>
        </scope></query></persistedQuery>
        """
        let result = try SearchMSImporter.parse(Data(xml.utf8), homeDirectory: Self.home)
        #expect(result.scopes.count == 2)
        if case .location(let location, _) = result.scopes[0] { #expect(location == .thisMac) } else { Issue.record("expected This Mac") }
        #expect(result.scopes[1] == .folder(URL(fileURLWithPath: "/Volumes/Data/Shared", isDirectory: true), includesSubfolders: true))
        #expect(result.excludedScopes == [.needsFolderChoice(windowsPath: #"C:\Windows"#, includesSubfolders: true)])
    }

    @Test func notASearchFileThrowsCorrupt() throws {
        #expect(throws: ExplorerError.self) { try SearchMSImporter.parse(Data("<html><body/></html>".utf8), homeDirectory: Self.home) }
        #expect(throws: ExplorerError.self) { try SearchMSImporter.parse(Data("<unclosed".utf8), homeDirectory: Self.home) }
    }

    @Test func importFileReadsFromDisk() throws {
        let fixture = try StoreFixture()
        let url = try fixture.file("Budget.search-ms", contents: Self.documentsSearch)
        let result = try SearchMSImporter.importFile(at: url, homeDirectory: fixture.home)
        #expect(result.scopes == [.folder(fixture.home.appendingPathComponent("Documents", isDirectory: true).standardizedFileURL, includesSubfolders: true)])
        #expect(throws: ExplorerError.self) { try SearchMSImporter.importFile(at: fixture.url("missing.search-ms"), homeDirectory: fixture.home) }
    }
}
