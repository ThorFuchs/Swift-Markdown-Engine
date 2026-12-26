import MarkdownSemantics
import MarkdownSession

let session = MarkdownSession()
let first = try await session.open(SourceText("""
    # Shopping

    Bread and milk.

    Remember the bag.
    """))
print("Opened:", first.inserted.count, "blocks")

// Replace "milk" with "cheese". Ranges count UTF-8 bytes.
let edit = SourceEdit(base: first.revision, range: 22..<26, replacement: "cheese")
let delta = try await session.apply(edit)

print("Changed:", delta.changed.count, "block")
print("Kept:", delta.unchanged.count, "blocks")
