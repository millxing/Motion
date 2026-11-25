import AppKit

let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
print("Frontmost:", NSWorkspace.shared.frontmostApplication?.localizedName ?? "unknown")
for (index, window) in windows.enumerated() {
    guard let owner = window[kCGWindowOwnerName as String] as? String,
          let layer = window[kCGWindowLayer as String] as? Int,
          layer < 0 || owner == "Motion" else { continue }
    print(index, owner, layer, window[kCGWindowBounds as String] ?? "")
}
