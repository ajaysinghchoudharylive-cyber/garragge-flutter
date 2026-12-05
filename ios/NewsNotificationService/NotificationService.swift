import Foundation
import ImageIO
import UserNotifications
import os.log

final class NotificationService: UNNotificationServiceExtension, URLSessionDataDelegate {
    private let maxBytes = 5 * 1024 * 1024
    private let lock = NSLock()
    private var handler: ((UNNotificationContent) -> Void)?
    private var content: UNMutableNotificationContent?
    private var session: URLSession?
    private var received = Data()

    override func didReceive(
        _ request: UNNotificationRequest,
        withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        guard let mutableContent = request.content.mutableCopy() as? UNMutableNotificationContent else {
            contentHandler(request.content)
            return
        }
        handler = contentHandler
        content = mutableContent

        let data = request.content.userInfo
        guard let type = data["type"] as? String, type.uppercased() == "NEWS",
              let image = data["image"] as? String,
              let url = URL(string: image), url.scheme?.lowercased() == "https",
              url.host != nil else {
            finish()
            return
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 15
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let imageSession = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
        session = imageSession
        imageSession.dataTask(with: url).resume()
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(request.url?.scheme?.lowercased() == "https" ? request : nil)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              response.expectedContentLength <= Int64(maxBytes) else {
            os_log("News notification image response rejected", type: .error)
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard received.count + data.count <= maxBytes else {
            os_log("News notification image exceeds size limit", type: .error)
            dataTask.cancel()
            return
        }
        received.append(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard error == nil else {
            os_log("News notification image download failed: %{public}@", type: .error, error!.localizedDescription)
            finish()
            return
        }
        do {
            let attachment = try makeAttachment()
            finish(attachment: attachment)
        } catch {
            os_log("News notification image attachment failed: %{public}@", type: .error, error.localizedDescription)
            finish()
        }
    }

    private func makeAttachment() throws -> UNNotificationAttachment {
        guard let source = CGImageSourceCreateWithData(received as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1024,
              ] as CFDictionary) else {
            throw NSError(domain: "NewsNotification", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Unsupported image"
            ])
        }
        let encoded = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(encoded, "public.jpeg" as CFString, 1, nil) else {
            throw NSError(domain: "NewsNotification", code: 2)
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw NSError(domain: "NewsNotification", code: 3)
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("news.jpg")
        try (encoded as Data).write(to: file, options: .atomic)
        return try UNNotificationAttachment(identifier: "news-image", url: file)
    }

    private func finish(attachment: UNNotificationAttachment? = nil) {
        lock.lock()
        let callback = handler
        let result = content
        handler = nil
        content = nil
        lock.unlock()
        session?.invalidateAndCancel()
        if let result, let callback {
            if let attachment { result.attachments = [attachment] }
            callback(result)
        }
    }

    override func serviceExtensionTimeWillExpire() {
        finish()
    }
}
