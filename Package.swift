// swift-tools-version: 5.9
import PackageDescription
let package = Package(name:"ControlCenterCore", platforms:[.macOS(.v13)],targets:[
    .target(name:"Core",path:"Shared"),
    .testTarget(name:"CoreTests",dependencies:["Core"],path:"Tests")
])
