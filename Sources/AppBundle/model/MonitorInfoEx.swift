extension MonitorInfo {
    @MainActor
    var visibleRectPaddedByOuterGaps: Rect {
        let topLeft = visibleRect.topLeftCorner
        let gaps = ResolvedGaps(gaps: config.gaps, monitor: self)
        var left = gaps.outer.left.toDouble()
        var top = gaps.outer.top.toDouble()
        var right = gaps.outer.right.toDouble()
        var bottom = gaps.outer.bottom.toDouble()
        // Reserve space for the workspace bar, so that tiled windows don't slide under it.
        // 'top' is exempt: the bar is embedded into the menu bar band,
        // which visibleRect already excludes
        let bar = config.workspaceBar
        if isMain, bar.enable, TrayMenuModel.shared.isEnabled {
            let thickness = bar.height.toDouble() + workspaceBarMargin
            switch bar.position {
                case .left: left += thickness
                case .right: right += thickness
                case .bottom: bottom += thickness
                case .top: break
            }
        }
        return Rect(
            topLeftX: topLeft.x + left,
            topLeftY: topLeft.y + top,
            width: visibleRect.width - left - right,
            height: visibleRect.height - top - bottom,
        )
    }

    var monitorId_oneBased: Int? {
        let sorted = globalSortedMonitorInfos
        let origin = self.rect.topLeftCorner
        return sorted.firstIndex { $0.rect.topLeftCorner == origin }.map { $0 + 1 }
    }
}
