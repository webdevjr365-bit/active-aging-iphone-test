# Writes IPhone.xcodeproj: one UI test and nothing else.
import pathlib
import plistlib

SHARED = {
    'CODE_SIGNING_ALLOWED': 'YES',
    'CODE_SIGNING_REQUIRED': 'NO',
    'CODE_SIGN_IDENTITY': '-',
    'CODE_SIGN_STYLE': 'Manual',
    'IPHONEOS_DEPLOYMENT_TARGET': '17.0',
    'SDKROOT': 'iphoneos',
    'SWIFT_VERSION': '5.0',
    'TARGETED_DEVICE_FAMILY': '1',
}
TEST = {
    'GENERATE_INFOPLIST_FILE': 'YES',
    'PRODUCT_BUNDLE_IDENTIFIER': 'dev.pages.active-aging-app.uitests',
    'PRODUCT_NAME': '$(TARGET_NAME)',
}


def ident(n):
    return f'{n:024X}'


P, G, PRODUCTS, F, B, T, SRC, FRM, RES, PD, PC, TD, TC, TL, PL = map(ident, range(1, 16))
objects = {
    P: {'isa': 'PBXProject', 'attributes': {'LastUpgradeCheck': '2600'},
        'buildConfigurationList': PL, 'compatibilityVersion': 'Xcode 14.0',
        'developmentRegion': 'en', 'hasScannedForEncodings': '0',
        'knownRegions': ['en', 'Base'], 'mainGroup': G,
        'productRefGroup': PRODUCTS, 'projectDirPath': '', 'projectRoot': '',
        'targets': [T]},
    G: {'isa': 'PBXGroup', 'children': [F, PRODUCTS], 'sourceTree': '<group>'},
    PRODUCTS: {'isa': 'PBXGroup', 'children': [B], 'name': 'Products',
               'sourceTree': '<group>'},
    F: {'isa': 'PBXFileReference', 'lastKnownFileType': 'sourcecode.swift',
        'path': 'UITests/IPhoneTest.swift', 'name': 'IPhoneTest.swift',
        'sourceTree': '<group>'},
    B: {'isa': 'PBXFileReference', 'explicitFileType': 'wrapper.cfbundle',
        'includeInIndex': '0', 'path': 'UITests.xctest',
        'sourceTree': 'BUILT_PRODUCTS_DIR'},
    T: {'isa': 'PBXNativeTarget', 'buildConfigurationList': TL,
        'buildPhases': [SRC, FRM, RES], 'buildRules': [], 'dependencies': [],
        'name': 'UITests', 'productName': 'UITests', 'productReference': B,
        'productType': 'com.apple.product-type.bundle.ui-testing'},
    SRC: {'isa': 'PBXSourcesBuildPhase', 'buildActionMask': '2147483647',
          'files': [ident(16)], 'runOnlyForDeploymentPostprocessing': '0'},
    FRM: {'isa': 'PBXFrameworksBuildPhase', 'buildActionMask': '2147483647',
          'files': [], 'runOnlyForDeploymentPostprocessing': '0'},
    RES: {'isa': 'PBXResourcesBuildPhase', 'buildActionMask': '2147483647',
          'files': [], 'runOnlyForDeploymentPostprocessing': '0'},
    ident(16): {'isa': 'PBXBuildFile', 'fileRef': F},
    PL: {'isa': 'XCConfigurationList', 'buildConfigurations': [PD, PC],
         'defaultConfigurationIsVisible': '0',
         'defaultConfigurationName': 'Release'},
    TL: {'isa': 'XCConfigurationList', 'buildConfigurations': [TD, TC],
         'defaultConfigurationIsVisible': '0',
         'defaultConfigurationName': 'Release'},
}
for key, name, settings in [(PD, 'Debug', SHARED), (PC, 'Release', SHARED),
                            (TD, 'Debug', TEST), (TC, 'Release', TEST)]:
    objects[key] = {'isa': 'XCBuildConfiguration', 'name': name,
                    'buildSettings': dict(settings)}

here = pathlib.Path(__file__).parent / 'IPhone.xcodeproj'
schemes = here / 'xcshareddata' / 'xcschemes'
schemes.mkdir(parents=True, exist_ok=True)
(here / 'project.pbxproj').write_bytes(plistlib.dumps({
    'archiveVersion': '1', 'classes': {}, 'objectVersion': '56',
    'objects': objects, 'rootObject': P}))
(schemes / 'IPhone.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2600" version="1.7">
  <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES">
  </BuildAction>
  <TestAction buildConfiguration="Debug"
      selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv="YES">
    <Testables>
      <TestableReference skipped="NO" parallelizable="NO">
        <BuildableReference BuildableIdentifier="primary"
            BlueprintIdentifier="{T}" BuildableName="UITests.xctest"
            BlueprintName="UITests" ReferencedContainer="container:IPhone.xcodeproj">
        </BuildableReference>
      </TestableReference>
    </Testables>
  </TestAction>
</Scheme>
''', encoding='utf-8', newline='\n')
print('wrote', here)
