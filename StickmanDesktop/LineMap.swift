import SwiftUI

/// 一條固定的線，重新取樣並磨平之後的形狀。火柴人沿著它走和爬。
struct LinePath {
    /// 重新取樣後相鄰兩點的距離
    static let spacing: CGFloat = 4
    /// 線比這個角度（弧度，約 50 度）陡才算陡
    static let steepAngle: CGFloat = 0.87
    /// 陡的一段比這個高才用爬的，比較矮的當成一階，用走的跨上去。背景格線一格是 24 點，這裡是一格半。
    static let stepHeight: CGFloat = 36
    /// 兩段陡的中間，平的部分比這個點數短（約 12 點長）就當成同一段：踏面太窄的樓梯其實是陡坡
    private static let shortestTread = 3

    let id: UUID
    /// 每隔 spacing 一點
    let points: [CGPoint]
    /// 每一點是不是在要用爬的那一段裡
    private let climbs: [Bool]

    init?(id: UUID, stroke: [CGPoint]) {
        let line = Self.smoothed(Self.resampled(stroke))
        guard line.count >= 2 else { return nil }
        self.id = id
        points = line
        climbs = Self.climbSections(of: line)
    }

    /// 找出要用爬的部分：連續陡的一段，而且從頭到尾的高度差超過 stepHeight。
    private static func climbSections(of line: [CGPoint]) -> [Bool] {
        let reach = 2
        let steep = line.indices.map { index -> Bool in
            let from = line[max(index - reach, 0)], to = line[min(index + reach, line.count - 1)]
            return atan2(abs(to.y - from.y), abs(to.x - from.x)) > steepAngle
        }
        // 連續陡的區段，中間很短的平段併進去
        var runs: [ClosedRange<Int>] = []
        for index in line.indices where steep[index] {
            if let last = runs.last, index - last.upperBound <= shortestTread {
                runs[runs.count - 1] = last.lowerBound...index
            } else {
                runs.append(index...index)
            }
        }
        var result = [Bool](repeating: false, count: line.count)
        for run in runs {
            // 轉角附近的點因為前後平均不算陡，量高度時往兩邊各多看一點
            let bottom = max(run.lowerBound - reach, 0), top = min(run.upperBound + reach, line.count - 1)
            guard abs(line[top].y - line[bottom].y) > stepHeight else { continue }
            for index in run { result[index] = true }
        }
        return result
    }

    /// distance 是從第一點沿著線量的距離
    func point(at distance: CGFloat) -> CGPoint {
        let position = min(max(distance / Self.spacing, 0), CGFloat(points.count - 1))
        let index = min(Int(position), points.count - 2)
        let t = position - CGFloat(index)
        return CGPoint(x: lerp(points[index].x, points[index + 1].x, t),
                       y: lerp(points[index].y, points[index + 1].y, t))
    }

    /// 線在這裡的方向（往距離增加的那一邊），長度為 1。
    /// reach 是前後各看幾個點：看得遠，小的轉折（例如樓梯的一階）就會被當成斜坡。
    func direction(at distance: CGFloat, reach: Int = 2) -> CGVector {
        let index = min(max(Int((distance / Self.spacing).rounded()), 0), points.count - 1)
        let from = points[max(index - reach, 0)], to = points[min(index + reach, points.count - 1)]
        let length = max(hypot(to.x - from.x, to.y - from.y), 0.001)
        return CGVector(dx: (to.x - from.x) / length, dy: (to.y - from.y) / length)
    }

    /// 這裡要不要用爬的：0 是用走的，1 是用爬的，兩者交界的地方是中間值。
    func steepness(at distance: CGFloat) -> CGFloat {
        let index = min(max(Int((distance / Self.spacing).rounded()), 0), points.count - 1)
        let window = max(index - 2, 0)...min(index + 2, points.count - 1)
        return CGFloat(window.filter { climbs[$0] }.count) / CGFloat(window.count)
    }

    /// 沿著筆畫每隔 spacing 取一點
    private static func resampled(_ stroke: [CGPoint]) -> [CGPoint] {
        guard var previous = stroke.first else { return [] }
        var result = [previous]
        var needed = spacing
        for point in stroke.dropFirst() {
            var remaining = hypot(point.x - previous.x, point.y - previous.y)
            while remaining >= needed, remaining > 0 {
                let t = needed / remaining
                previous = CGPoint(x: lerp(previous.x, point.x, t), y: lerp(previous.y, point.y, t))
                result.append(previous)
                remaining -= needed
                needed = spacing
            }
            needed -= remaining
            previous = point
        }
        return result
    }

    /// 每一點和前後兩點平均，做兩次。頭尾不動。
    private static func smoothed(_ line: [CGPoint]) -> [CGPoint] {
        guard line.count >= 3 else { return line }
        var result = line
        for _ in 0..<2 {
            let source = result
            for index in 1..<(source.count - 1) {
                result[index] = CGPoint(
                    x: (source[index - 1].x + 2 * source[index].x + source[index + 1].x) / 4,
                    y: (source[index - 1].y + 2 * source[index].y + source[index + 1].y) / 4)
            }
        }
        return result
    }
}

/// 沙盒裡所有固定的線連成的路線圖。
///
/// 每條線上的取樣點是一個節點。火柴人可以：
/// - 從地面跳上離地不高的點，也可以從那些點跳回地面
/// - 沿著線走到相鄰的點
/// - 從一條線跳到另一條線上夠近的點（往上跳的高度有限，往下可以跳得比較多）
///
/// 去某一條線的路線是從地面出發、花費最少的那一條，目的地是那條線上到得了的最高點。
struct LineMap {
    /// 從地面跳得上去的高度，也是線和線之間往上跳的高度上限
    static let hopReach: CGFloat = 46
    /// 線和線之間最多往下跳多少
    static let dropReach: CGFloat = 90
    /// 線和線之間最多跳多遠（水平、直線距離）
    static let jumpSpan: CGFloat = 60
    static let jumpDistance: CGFloat = 100
    /// 目的地至少要比進入那條線的地方高這麼多，否則當成平的線，走到另一頭
    private static let worthClimbing: CGFloat = 12
    /// 比這個點數短的線（約 28 點長）不會特地上去，但可以當成去別條線的落腳處
    private static let shortestDestination = 8

    /// 路線的一段
    enum Leg {
        /// 沿著 paths[line] 從 from 走到 to（沿線的距離）
        case along(line: Int, from: CGFloat, to: CGFloat)
        /// 從一點跳到另一點（螢幕座標）
        case jump(from: CGPoint, to: CGPoint)
    }

    struct Trip {
        var legs: [Leg]
        /// 和地面相接的那一點：上去的路線是起點，下來的路線是終點
        var groundPoint: CGPoint
        /// 那一點離地多高
        var groundElevation: CGFloat
        /// 路線結束在哪個節點（上去的路線用它來規劃怎麼下來）
        var end: Int
    }

    let paths: [LinePath]

    private let groundY: CGFloat
    /// icon 上緣當成的平台是 paths 裡的第幾條。平台不是畫的線：火柴人不會特地去、不會坐在上面等，
    /// 只在爬某條線時，從那條線跳得上去而且比線高，才把終點放在平台上。
    private let platformLines: Set<Int>
    /// 每條線的第一個節點是第幾個
    private let lineStart: [Int]
    /// 每個節點站不站得上去（低於地面的不行）
    private let standable: [Bool]
    /// 每個節點屬於哪條線的第幾點
    private let nodeLine: [Int]
    private let nodeIndex: [Int]
    private let position: [CGPoint]
    private let elevation: [CGFloat]
    private let edges: [[(to: Int, cost: CGFloat)]]
    /// 可以和地面互相跳的節點
    private let groundNodes: [Int]
    /// 從地面到每個節點的最少花費和上一個節點（-1 是地面）
    private let fromGround: (cost: [CGFloat], previous: [Int])

    /// platforms 是可以站上去的 icon 上緣，每一個是一條平的線
    init(lines: [(id: UUID, points: [CGPoint])], groundY: CGFloat, floor: ClosedRange<CGFloat>,
         platforms: [(id: UUID, points: [CGPoint])] = []) {
        self.groundY = groundY
        let drawn = lines.compactMap { LinePath(id: $0.id, stroke: $0.points) }
        let tops = platforms.compactMap { LinePath(id: $0.id, stroke: $0.points) }
        // 平台放在前面：畫新的線時，平台和原本的線在 paths 裡的位置都不變，進行中的路線還能用
        paths = tops + drawn
        let platformLines = Set(0..<tops.count)
        self.platformLines = platformLines

        var nodeLine: [Int] = [], nodeIndex: [Int] = [], position: [CGPoint] = [], elevation: [CGFloat] = []
        var lineStart: [Int] = []
        for (line, path) in paths.enumerated() {
            lineStart.append(position.count)
            for (index, point) in path.points.enumerated() {
                nodeLine.append(line)
                nodeIndex.append(index)
                position.append(point)
                elevation.append(groundY - point.y)
            }
        }
        // 低於地面的部分（畫在 dock 上）站不上去
        let canStand = elevation.map { $0 >= -3 }

        var edges = [[(to: Int, cost: CGFloat)]](repeating: [], count: position.count)
        for node in position.indices where canStand[node] {
            let next = node + 1
            if next < position.count, nodeLine[next] == nodeLine[node], canStand[next] {
                edges[node].append((next, LinePath.spacing))
                edges[next].append((node, LinePath.spacing))
            }
        }

        // 線和線之間的跳躍。每三個點取一個當跳躍點（線的尾端一定取），用格子分區，只比對附近的點。
        let cell = Self.jumpDistance
        var buckets: [SIMD2<Int>: [Int]] = [:]
        let lastIndex = paths.map { $0.points.count - 1 }
        let jumpNodes = position.indices.filter {
            canStand[$0] && (nodeIndex[$0] % 3 == 0 || nodeIndex[$0] == lastIndex[nodeLine[$0]])
        }
        for node in jumpNodes {
            buckets[SIMD2(Int((position[node].x / cell).rounded(.down)), Int((position[node].y / cell).rounded(.down))), default: []].append(node)
        }
        var nearest = [(to: Int, distance: CGFloat)](repeating: (-1, .infinity), count: paths.count)
        var touched: [Int] = []
        for node in jumpNodes {
            let home = SIMD2(Int((position[node].x / cell).rounded(.down)), Int((position[node].y / cell).rounded(.down)))
            // 對每一條別的線只留最近的那個落點：落點之後可以沿著線走，留更多只會讓圖變大
            for line in touched { nearest[line] = (-1, .infinity) }
            touched.removeAll(keepingCapacity: true)
            for dx in -1...1 {
                for dy in -1...1 {
                    for other in buckets[SIMD2(home.x + dx, home.y + dy)] ?? [] where nodeLine[other] != nodeLine[node] {
                        let rise = elevation[other] - elevation[node]
                        let distance = hypot(position[other].x - position[node].x, position[other].y - position[node].y)
                        guard abs(position[other].x - position[node].x) <= Self.jumpSpan,
                              rise <= Self.hopReach, rise >= -Self.dropReach, distance <= Self.jumpDistance else { continue }
                        let line = nodeLine[other]
                        if distance < nearest[line].distance {
                            if nearest[line].to < 0 { touched.append(line) }
                            nearest[line] = (other, distance)
                        }
                    }
                }
            }
            for line in touched {
                let target = nearest[line]
                // 跳比走貴，能走就不跳；兩條線交叉的地方幾乎不用花費
                edges[node].append((target.to, target.distance < 8 ? target.distance + 1 : 30 + 2 * target.distance))
            }
        }

        self.lineStart = lineStart
        self.standable = canStand
        self.nodeLine = nodeLine
        self.nodeIndex = nodeIndex
        self.position = position
        self.elevation = elevation
        self.edges = edges
        groundNodes = position.indices.filter {
            canStand[$0] && elevation[$0] <= Self.hopReach && floor.contains(position[$0].x)
                && !platformLines.contains(nodeLine[$0])
        }
        fromGround = Self.cheapest(from: groundNodes.map { ($0, Self.groundCost(elevation[$0])) },
                                   edges: edges, count: position.count)
    }

    /// 火柴人會特地上去的線：從地面走得到，而且不是太短
    var reachable: Set<UUID> {
        var result: Set<UUID> = []
        for node in position.indices where fromGround.cost[node].isFinite
            && paths[nodeLine[node]].points.count >= Self.shortestDestination && !platformLines.contains(nodeLine[node]) {
            result.insert(paths[nodeLine[node]].id)
        }
        return result
    }

    /// 從地面到這條線上最高點的路線。到不了回傳 nil。
    /// 從這條線跳得上去的 icon 比線上最高點還高時，終點改在那個 icon 上緣的中間。
    func tripUp(to id: UUID) -> Trip? {
        guard let line = paths.firstIndex(where: { $0.id == id }), !platformLines.contains(line),
              paths[line].points.count >= Self.shortestDestination else { return nil }
        let onLine = position.indices.filter { nodeLine[$0] == line && fromGround.cost[$0].isFinite }
        guard let first = onLine.first, let last = onLine.last,
              let cheapest = onLine.map({ fromGround.cost[$0] }).min(),
              var highest = onLine.max(by: { elevation[$0] < elevation[$1] }) else { return nil }
        if let top = platformTop(above: highest, via: Set(onLine)) { highest = top }
        // 進入這條線的地方：花費差不多的點裡，選最靠近線的一端的，上去之後可以走完整條
        let arrival = onLine.filter { fromGround.cost[$0] <= cheapest + 6 }
            .min(by: { min($0 - first, last - $0) < min($1 - first, last - $1) }) ?? first

        var nodes: [Int]
        if elevation[highest] - elevation[arrival] >= Self.worthClimbing {
            nodes = path(to: highest)
        } else {
            // 平的線：從進入的地方沿著線走到比較遠的那一頭
            let far = arrival - first >= last - arrival ? first : last
            let walk = Array(stride(from: arrival, through: far, by: far >= arrival ? 1 : -1))
            nodes = path(to: arrival)
            // 中間有站不上去的地方（線穿過 dock）就只到進入的地方
            if walk.allSatisfy({ fromGround.cost[$0].isFinite }) { nodes += walk.dropFirst() }
        }
        guard let start = nodes.first, let end = nodes.last else { return nil }
        return Trip(legs: legs(through: nodes), groundPoint: position[start],
                    groundElevation: max(0, elevation[start]), end: end)
    }

    /// 經過 lineNodes 才到得了、而且比 node 高的平台裡最高的那一個，回傳它中間的節點。
    /// 一樣高的平台（同一排的 icon）選離 node 最近的。
    private func platformTop(above node: Int, via lineNodes: Set<Int>) -> Int? {
        var best: (line: Int, elevation: CGFloat, distance: CGFloat)?
        for line in platformLines.sorted() {
            let start = lineStart[line]
            let count = paths[line].points.count
            // 平台上任一點的最便宜路線經過這條線，就算這條線上得去
            let throughLine = (start..<(start + count)).contains { platformNode in
                guard fromGround.cost[platformNode].isFinite else { return false }
                var current = platformNode
                while current >= 0 {
                    if lineNodes.contains(current) { return true }
                    current = fromGround.previous[current]
                }
                return false
            }
            let height = elevation[start]
            let middle = paths[line].points[paths[line].points.count / 2]
            let distance = abs(middle.x - position[node].x)
            guard throughLine, height > elevation[node] + 4 else { continue }
            if let best, height < best.elevation - 1 || (height <= best.elevation + 1 && distance >= best.distance) { continue }
            best = (line, height, distance)
        }
        guard let best else { return nil }
        let middle = lineStart[best.line] + paths[best.line].points.count / 2
        return fromGround.cost[middle].isFinite ? middle : nil
    }

    /// 這個節點在 icon 上緣（平台）上
    func isPlatform(node: Int) -> Bool {
        position.indices.contains(node) && platformLines.contains(nodeLine[node])
    }

    /// 從地面到某個節點、花費最少的那一串節點
    private func path(to node: Int) -> [Int] {
        var nodes = [node]
        while let last = nodes.last, fromGround.previous[last] >= 0 { nodes.append(fromGround.previous[last]) }
        return nodes.reversed()
    }

    /// 從某個節點回到地面的路線。回不去（只能直接往下掉）回傳 nil。
    func tripDown(from node: Int) -> Trip? {
        guard var trip = trip(from: node, toAny: groundNodes.map { ($0, Self.groundCost(elevation[$0])) }) else { return nil }
        trip.groundPoint = position[trip.end]
        trip.groundElevation = max(0, elevation[trip.end])
        return trip
    }

    // MARK: 去碰 icon 用的查詢

    /// 站得上去、而且不在陡坡上的節點：火柴人可以站在這裡伸腳或起跳
    var perches: [(node: Int, point: CGPoint)] {
        position.indices.compactMap { node in
            // 平台不算：碰 icon 的路線終點必須在畫的線上
            guard standable[node], !platformLines.contains(nodeLine[node]) else { return nil }
            let steep = paths[nodeLine[node]].steepness(at: CGFloat(nodeIndex[node]) * LinePath.spacing)
            return steep < 0.5 ? (node, position[node]) : nil
        }
    }

    /// 站得住的節點：不陡的線上，或 icon 上緣
    func canStand(node: Int) -> Bool {
        guard position.indices.contains(node), standable[node] else { return false }
        if platformLines.contains(nodeLine[node]) { return true }
        return paths[nodeLine[node]].steepness(at: CGFloat(nodeIndex[node]) * LinePath.spacing) < 0.5
    }

    func point(of node: Int) -> CGPoint { position[node] }

    /// 從地面走得到這個節點。reachable 是以整條線算的，同一條線上可能有一段走不到（例如中間穿過 dock）。
    func isReachable(node: Int) -> Bool {
        position.indices.contains(node) && fromGround.cost[node].isFinite
    }

    func lineID(of node: Int) -> UUID { paths[nodeLine[node]].id }

    /// 位置剛好在 point 的節點（跳躍的落點用它找回是哪個節點）
    func node(at point: CGPoint) -> Int? { position.firstIndex(of: point) }

    /// 這個 id 的線現在是 paths 的第幾條
    func lineIndex(of id: UUID) -> Int? { paths.firstIndex { $0.id == id } }

    /// 節點在自己那條線上是第幾個
    func indexOnLine(of node: Int) -> Int { nodeIndex[node] }

    /// 某條線（以 id 指定）上的第 index 個節點
    func node(lineID id: UUID, index: Int) -> Int? {
        guard let line = lineIndex(of: id), index >= 0, index < paths[line].points.count else { return nil }
        return lineStart[line] + index
    }

    /// 某條線上離 distance（沿線的距離）最近的節點
    func node(line: Int, distance: CGFloat) -> Int? {
        guard paths.indices.contains(line) else { return nil }
        let index = min(max(Int((distance / LinePath.spacing).rounded()), 0), paths[line].points.count - 1)
        return lineStart[line] + index
    }

    /// 從某個節點到 targets 其中一個節點的路線。groundPoint 填的是終點的位置。
    func trip(from node: Int, toAny targets: [(node: Int, extra: CGFloat)]) -> Trip? {
        guard position.indices.contains(node), !targets.isEmpty else { return nil }
        let search = Self.cheapest(from: [(node, 0)], edges: edges, count: position.count)
        guard let best = targets.filter({ search.cost[$0.node].isFinite })
            .min(by: { search.cost[$0.node] + $0.extra < search.cost[$1.node] + $1.extra }) else { return nil }
        var nodes = [best.node]
        while let last = nodes.last, search.previous[last] >= 0 { nodes.append(search.previous[last]) }
        nodes.reverse()
        return Trip(legs: legs(through: nodes), groundPoint: position[best.node],
                    groundElevation: max(0, elevation[best.node]), end: best.node)
    }

    /// 和地面之間跳一次的花費：越高越貴，所以會選離地最近的地方上下
    private static func groundCost(_ elevation: CGFloat) -> CGFloat {
        10 + 1.5 * max(0, elevation)
    }

    /// 把一串節點合併成「沿著線走」和「跳」兩種路段
    private func legs(through nodes: [Int]) -> [Leg] {
        var result: [Leg] = []
        for (from, to) in zip(nodes, nodes.dropFirst()) {
            let line = nodeLine[from]
            if nodeLine[to] == line, abs(nodeIndex[to] - nodeIndex[from]) == 1 {
                let end = CGFloat(nodeIndex[to]) * LinePath.spacing
                if case .along(let previous, let start, _) = result.last, previous == line {
                    result[result.count - 1] = .along(line: line, from: start, to: end)
                } else {
                    result.append(.along(line: line, from: CGFloat(nodeIndex[from]) * LinePath.spacing, to: end))
                }
            } else {
                result.append(.jump(from: position[from], to: position[to]))
            }
        }
        return result
    }

    /// 從幾個起點出發，到每個節點的最少花費（Dijkstra，用二元堆積取最小的）
    private static func cheapest(from starts: [(node: Int, cost: CGFloat)],
                                 edges: [[(to: Int, cost: CGFloat)]],
                                 count: Int) -> (cost: [CGFloat], previous: [Int]) {
        var cost = [CGFloat](repeating: .infinity, count: count)
        var previous = [Int](repeating: -1, count: count)
        var heap: [(cost: CGFloat, node: Int)] = []

        func push(_ entry: (cost: CGFloat, node: Int)) {
            heap.append(entry)
            var child = heap.count - 1
            while child > 0 {
                let parent = (child - 1) / 2
                guard heap[child].cost < heap[parent].cost else { break }
                heap.swapAt(child, parent)
                child = parent
            }
        }
        func pop() -> (cost: CGFloat, node: Int)? {
            guard let top = heap.first else { return nil }
            let last = heap.removeLast()
            if !heap.isEmpty {
                heap[0] = last
                var parent = 0
                while true {
                    let left = 2 * parent + 1, right = left + 1
                    var smallest = parent
                    if left < heap.count, heap[left].cost < heap[smallest].cost { smallest = left }
                    if right < heap.count, heap[right].cost < heap[smallest].cost { smallest = right }
                    if smallest == parent { break }
                    heap.swapAt(parent, smallest)
                    parent = smallest
                }
            }
            return top
        }

        for start in starts where start.cost < cost[start.node] {
            cost[start.node] = start.cost
            push((start.cost, start.node))
        }
        while let (reached, node) = pop() {
            // 同一個節點可能被放進去好幾次，只處理花費最少的那一次
            guard reached <= cost[node] else { continue }
            for edge in edges[node] where reached + edge.cost < cost[edge.to] {
                cost[edge.to] = reached + edge.cost
                previous[edge.to] = node
                push((cost[edge.to], edge.to))
            }
        }
        return (cost, previous)
    }
}
