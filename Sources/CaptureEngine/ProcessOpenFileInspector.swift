import Darwin
import Foundation

public protocol ProcessOpenFileInspecting: Sendable {
    func openPDFFilePaths(pid: pid_t) -> [String]
}

public struct LiveProcessOpenFileInspector: ProcessOpenFileInspecting, Sendable {
    private static let fdListHeadroomSlots = 16
    private static let maxMemoryRegions = 8192

    public init() {}

    public func openPDFFilePaths(pid: pid_t) -> [String] {
        guard pid > 0 else { return [] }

        var rawPaths = openFileDescriptorPaths(pid: pid)
        rawPaths.append(contentsOf: memoryMappedPaths(pid: pid))
        return Self.filterCandidatePDFPaths(rawPaths)
    }

    internal static func filterCandidatePDFPaths(_ paths: [String]) -> [String] {
        var seen: Set<String> = []
        var filtered: [String] = []
        filtered.reserveCapacity(paths.count)

        for rawPath in paths {
            let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("/") else { continue }

            let standardized = (trimmed as NSString).standardizingPath
            guard standardized.hasPrefix("/"),
                  standardized.lowercased().hasSuffix(".pdf") else {
                continue
            }

            if standardized.hasPrefix("/System/")
                || standardized.contains(".app/Contents/")
                || standardized.contains("/Library/Caches/") {
                continue
            }

            if seen.insert(standardized).inserted {
                filtered.append(standardized)
            }
        }

        return filtered
    }

    private func openFileDescriptorPaths(pid: pid_t) -> [String] {
        let initialBytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard initialBytes > 0 else { return [] }

        let fdStride = MemoryLayout<proc_fdinfo>.stride
        let slotCount = (Int(initialBytes) / fdStride) + Self.fdListHeadroomSlots
        guard slotCount > 0 else { return [] }

        var fdInfos = Array(repeating: proc_fdinfo(), count: slotCount)
        let bufferSize = Int32(clamping: fdInfos.count * fdStride)
        let actualBytes = fdInfos.withUnsafeMutableBytes { rawBuffer -> Int32 in
            guard let baseAddress = rawBuffer.baseAddress else { return 0 }
            return proc_pidinfo(pid, PROC_PIDLISTFDS, 0, baseAddress, bufferSize)
        }
        guard actualBytes > 0 else { return [] }

        let count = min(Int(actualBytes) / fdStride, fdInfos.count)
        let vnodeInfoSize = Int32(MemoryLayout<vnode_fdinfowithpath>.size)

        var paths: [String] = []
        for index in 0..<count {
            let info = fdInfos[index]
            guard info.proc_fdtype == PROX_FDTYPE_VNODE else { continue }

            var vnodeInfo = vnode_fdinfowithpath()
            let filled = withUnsafeMutableBytes(of: &vnodeInfo) { rawBuffer -> Int32 in
                guard let baseAddress = rawBuffer.baseAddress else { return 0 }
                return proc_pidfdinfo(pid, info.proc_fd, PROC_PIDFDVNODEPATHINFO, baseAddress, vnodeInfoSize)
            }
            guard filled == vnodeInfoSize else { continue }

            if let path = Self.extractPath(from: vnodeInfo.pvip.vip_path) {
                paths.append(path)
            }
        }
        return paths
    }

    private func memoryMappedPaths(pid: pid_t) -> [String] {
        let regionInfoSize = Int32(MemoryLayout<proc_regionwithpathinfo>.size)
        var address: UInt64 = 0
        var paths: [String] = []

        for _ in 0..<Self.maxMemoryRegions {
            var regionInfo = proc_regionwithpathinfo()
            let filled = withUnsafeMutableBytes(of: &regionInfo) { rawBuffer -> Int32 in
                guard let baseAddress = rawBuffer.baseAddress else { return 0 }
                return proc_pidinfo(pid, PROC_PIDREGIONPATHINFO, address, baseAddress, regionInfoSize)
            }
            guard filled == regionInfoSize else { break }

            if let path = Self.extractPath(from: regionInfo.prp_vip.vip_path) {
                paths.append(path)
            }

            let regionAddress = regionInfo.prp_prinfo.pri_address
            let regionSize = regionInfo.prp_prinfo.pri_size
            guard regionSize > 0 else { break }

            let (nextAddress, overflow) = regionAddress.addingReportingOverflow(regionSize)
            guard !overflow, nextAddress > address else { break }
            address = nextAddress
        }

        return paths
    }

    private static func extractPath<T>(from cStringTuple: T) -> String? {
        withUnsafeBytes(of: cStringTuple) { rawBuffer in
            let bytes = rawBuffer.prefix { $0 != 0 }
            guard !bytes.isEmpty else { return nil }
            return String(bytes: bytes, encoding: .utf8)
        }
    }
}
