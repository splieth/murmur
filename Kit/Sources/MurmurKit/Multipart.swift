import Foundation

enum Multipart {
    static func contentType(boundary: String) -> String {
        "multipart/form-data; boundary=\(boundary)"
    }

    /// Writes the request body to a file, because background uploads only
    /// take files. The audio is copied in chunks to keep memory flat in the
    /// share extension.
    static func writeBody(
        file: URL, fileName: String, fields: [(name: String, value: String)] = [],
        boundary: String, to destination: URL
    ) throws {
        let fieldParts = fields.map { field in
            "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(field.name)\"\r\n\r\n\(field.value)\r\n"
        }.joined()
        let header = fieldParts + """
        --\(boundary)\r
        Content-Disposition: form-data; name="file"; filename="\(safeName(fileName))"\r
        Content-Type: application/octet-stream\r
        \r

        """
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }

        try output.write(contentsOf: Data(header.utf8))
        while let chunk = try input.read(upToCount: 1 << 20), !chunk.isEmpty {
            try output.write(contentsOf: chunk)
        }
        try output.write(contentsOf: Data("\r\n--\(boundary)--\r\n".utf8))
    }

    /// The sidecar only looks at the extension, so the rest is replaced.
    static func safeName(_ name: String) -> String {
        let ext = URL(fileURLWithPath: name).pathExtension.lowercased()
            .filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return "audio." + (ext.isEmpty ? "bin" : ext)
    }
}
