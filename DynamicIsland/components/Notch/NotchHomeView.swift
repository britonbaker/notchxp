/*
 * NotchXP (DynamicIsland)
 * Copyright (C) 2024-2026 NotchXP Contributors
 *
 * Originally from boring.notch project
 * Modified and adapted for NotchXP (DynamicIsland)
 * See NOTICE for details.
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program. If not, see <https://www.gnu.org/licenses/>.
 */

import Defaults
import SwiftUI

// MARK: - Main View

struct NotchHomeView: View {
    @EnvironmentObject var vm: DynamicIslandViewModel
    @ObservedObject var coordinator = DynamicIslandViewCoordinator.shared

    var body: some View {
        Group {
            if !coordinator.firstLaunch {
                PromptManagerView()
            }
        }
        .transition(.opacity.combined(with: .blurReplace))
        .blur(radius: vm.notchState == .closed ? 30 : 0)
    }
}

#Preview {
    NotchHomeView()
        .environmentObject(DynamicIslandViewModel())
}
