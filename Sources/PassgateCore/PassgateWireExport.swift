//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

// `PassgateExit` and the wire protocol live in the platform neutral module, so the Linux helper
// can use them. Re-exported, so everything that imports PassgateCore keeps seeing them.
@_exported import PassgateWire
