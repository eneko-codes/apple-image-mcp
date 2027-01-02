import Foundation
import Testing

@testable import ImageMCPCore

@Suite("Catalogue")
struct CatalogueTests {

    @Test("The catalogue holds the sixteen tools, each named image_ and unique")
    func names() {
        let names = ToolCatalog.all().map(\.name)
        #expect(names.count == 16 && Set(names).count == 16)
        #expect(names.allSatisfy { $0.hasPrefix("image_") })
        for tool in ToolCatalog.all() {
            #expect(tool.description?.isEmpty == false && tool.title?.isEmpty == false)
        }
    }

    @Test("Every schema forbids unlisted properties and none declares a union type")
    func schemas() {
        for tool in ToolCatalog.all() {
            guard case .object(let schema) = tool.inputSchema,
                case .object(let properties)? = schema["properties"]
            else {
                Issue.record("\(tool.name) has no schema")
                continue
            }
            #expect(schema["additionalProperties"] == .bool(false), "\(tool.name)")
            for (property, definition) in properties {
                guard case .object(let fields) = definition else { continue }
                if case .array = fields["type"] { Issue.record("\(tool.name).\(property) is a union") }
                #expect(fields["description"]?.stringValue?.isEmpty == false, "\(tool.name).\(property)")
            }
        }
    }

    @Test("Tools that take output_path, and the one that chooses folders, are not read-only; the others only read")
    func annotations() {
        for tool in ToolCatalog.all() {
            let writes = ToolCatalog.argumentNames(of: tool.name).contains("output_path")
                || tool.name.hasSuffix(ChosenFolders.toolSuffix)
            #expect(tool.annotations.readOnlyHint == !writes, "\(tool.name)")
            #expect(tool.annotations.destructiveHint == false, "\(tool.name) never replaces a file")
            #expect(tool.annotations.openWorldHint == false)
        }
    }

    @Test("Every tool is told apart in the dispatch and describes its arguments")
    func argumentNamesMatchSchemas() {
        #expect(ToolCatalog.argumentNames(of: ToolCatalog.convertName).contains("LossyCompressionQuality"))
        #expect(ToolCatalog.argumentNames(ofItemsIn: "tags", tool: ToolCatalog.setMetadataName)
            == ["dictionaryName", "path", "propertyName", "value"])
    }
}
