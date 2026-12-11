// 生成 Xcode 工程文件（LTX.xcodeproj/project.pbxproj）
import fs from 'node:fs';
import path from 'node:path';

const ROOT = process.cwd();
const PROJ = 'LTX.xcodeproj';
const TARGET = 'LTX';

const sources = [
  'LTXApp.swift',
  'Models.swift',
  'Store.swift',
  'SyncEngine.swift',
  'LibraryView.swift',
  'DetailView.swift',
  'SyncView.swift',
  'LANClient.swift',
  'OfflinePack.swift',
  'ChunkPack.swift',
  'KeepAlive.swift',
  'ImageViewer.swift',
];
const resources = ['collector.js', 'Assets.xcassets', 'silent.wav'];
const plist = 'Info.plist';

const hex = (n) => n.toString(16).toUpperCase().padStart(2, '0');
const id = (prefix, i) => { const n = String(i); return prefix + '0'.repeat(24 - prefix.length - n.length) + n; };

const fileRef = {};
const buildFile = {};
let counter = 1;
for (const f of sources) { fileRef[f] = id('F1', counter); buildFile[f] = id('B1', counter); counter++; }
for (const f of resources) { fileRef[f] = id('F1', counter); buildFile[f] = id('B1', counter); counter++; }
fileRef[plist] = id('F1', counter++);
const appRef = id('F1', 90);
const mainGroup = id('C1', 1);
const ltxGroup = id('C1', 2);
const productsGroup = id('C1', 3);
const sourcesPhase = id('C1', 4);
const frameworksPhase = id('C1', 5);
const resourcesPhase = id('C1', 6);
const targetId = id('D1', 1);
const projectId = id('E1', 1);
const projCfgList = id('E1', 2);
const targetCfgList = id('E1', 3);
const projDebug = id('E1', 4);
const projRelease = id('E1', 5);
const targetDebug = id('E1', 6);
const targetRelease = id('E1', 7);

const fileType = (f) => (f.endsWith('.swift') ? 'sourcecode.swift'
  : f.endsWith('.js') ? 'sourcecode.javascript'
  : f.endsWith('.xcassets') ? 'folder.assetcatalog'
  : f.endsWith('.wav') ? 'audio.wav'
  : 'text.plist.xml');

const lines = [];
lines.push('// !$*UTF8*$!');
lines.push('{');
lines.push('\tarchiveVersion = 1;');
lines.push('\tclasses = {');
lines.push('\t};');
lines.push('\tobjectVersion = 56;');
lines.push('\tobjects = {');
lines.push('');
lines.push('/* Begin PBXBuildFile section */');
for (const f of [...sources, ...resources]) {
  lines.push(`\t\t${buildFile[f]} /* ${f} in ${f.endsWith('.swift') ? 'Sources' : 'Resources'} */ = {isa = PBXBuildFile; fileRef = ${fileRef[f]} /* ${f} */; };`);
}
lines.push('/* End PBXBuildFile section */');
lines.push('');
lines.push('/* Begin PBXFileReference section */');
for (const f of [...sources, ...resources]) {
  lines.push(`\t\t${fileRef[f]} /* ${f} */ = {isa = PBXFileReference; lastKnownFileType = ${fileType(f)}; path = ${f}; sourceTree = "<group>"; };`);
}
lines.push(`\t\t${fileRef[plist]} /* Info.plist */ = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; };`);
lines.push(`\t\t${appRef} /* LTX.app */ = {isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = LTX.app; sourceTree = BUILT_PRODUCTS_DIR; };`);
lines.push('/* End PBXFileReference section */');
lines.push('');
lines.push('/* Begin PBXFrameworksBuildPhase section */');
lines.push(`\t\t${frameworksPhase} /* Frameworks */ = {`);
lines.push('\t\t\tisa = PBXFrameworksBuildPhase;');
lines.push('\t\t\tbuildActionMask = 2147483647;');
lines.push('\t\t\tfiles = (');
lines.push('\t\t\t);');
lines.push('\t\t\trunOnlyForDeploymentPostprocessing = 0;');
lines.push('\t\t};');
lines.push('/* End PBXFrameworksBuildPhase section */');
lines.push('');
lines.push('/* Begin PBXGroup section */');
lines.push(`\t\t${mainGroup} = {`);
lines.push('\t\t\tisa = PBXGroup;');
lines.push('\t\t\tchildren = (');
lines.push(`\t\t\t\t${ltxGroup} /* LTX */,`);
lines.push(`\t\t\t\t${productsGroup} /* Products */,`);
lines.push('\t\t\t);');
lines.push('\t\t\tsourceTree = "<group>";');
lines.push('\t\t};');
lines.push(`\t\t${ltxGroup} /* LTX */ = {`);
lines.push('\t\t\tisa = PBXGroup;');
lines.push('\t\t\tchildren = (');
for (const f of [...sources, ...resources]) lines.push(`\t\t\t\t${fileRef[f]} /* ${f} */,`);
lines.push(`\t\t\t\t${fileRef[plist]} /* Info.plist */,`);
lines.push('\t\t\t);');
lines.push('\t\t\tpath = LTX;');
lines.push('\t\t\tsourceTree = "<group>";');
lines.push('\t\t};');
lines.push(`\t\t${productsGroup} /* Products */ = {`);
lines.push('\t\t\tisa = PBXGroup;');
lines.push('\t\t\tchildren = (');
lines.push(`\t\t\t\t${appRef} /* LTX.app */,`);
lines.push('\t\t\t);');
lines.push('\t\t\tname = Products;');
lines.push('\t\t\tsourceTree = "<group>";');
lines.push('\t\t};');
lines.push('/* End PBXGroup section */');
lines.push('');
lines.push('/* Begin PBXNativeTarget section */');
lines.push(`\t\t${targetId} /* LTX */ = {`);
lines.push('\t\t\tisa = PBXNativeTarget;');
lines.push(`\t\t\tbuildConfigurationList = ${targetCfgList} /* Build configuration list for PBXNativeTarget "LTX" */;`);
lines.push('\t\t\tbuildPhases = (');
lines.push(`\t\t\t\t${sourcesPhase} /* Sources */,`);
lines.push(`\t\t\t\t${frameworksPhase} /* Frameworks */,`);
lines.push(`\t\t\t\t${resourcesPhase} /* Resources */,`);
lines.push('\t\t\t);');
lines.push('\t\t\tbuildRules = (');
lines.push('\t\t\t);');
lines.push('\t\t\tdependencies = (');
lines.push('\t\t\t);');
lines.push('\t\t\tname = LTX;');
lines.push('\t\t\tproductName = LTX;');
lines.push(`\t\t\tproductReference = ${appRef} /* LTX.app */;`);
lines.push('\t\t\tproductType = "com.apple.product-type.application";');
lines.push('\t\t};');
lines.push('/* End PBXNativeTarget section */');
lines.push('');
lines.push('/* Begin PBXProject section */');
lines.push(`\t\t${projectId} /* Project object */ = {`);
lines.push('\t\t\tisa = PBXProject;');
lines.push('\t\t\tattributes = {');
lines.push('\t\t\t\tBuildIndependentTargetsInParallel = 1;');
lines.push('\t\t\t\tLastSwiftUpdateCheck = 1600;');
lines.push('\t\t\t\tLastUpgradeCheck = 1600;');
lines.push('\t\t\t\tTargetAttributes = {');
lines.push(`\t\t\t\t\t${targetId} = {`);
lines.push('\t\t\t\t\t\tCreatedOnToolsVersion = 16.0;');
lines.push('\t\t\t\t\t};');
lines.push('\t\t\t\t};');
lines.push('\t\t\t};');
lines.push(`\t\t\tbuildConfigurationList = ${projCfgList} /* Build configuration list for PBXProject "LTX" */;`);
lines.push('\t\t\tcompatibilityVersion = "Xcode 14.0";');
lines.push('\t\t\tdevelopmentRegion = zh_CN;');
lines.push('\t\t\thasScannedForEncodings = 0;');
lines.push('\t\t\tknownRegions = (');
lines.push('\t\t\t\ten,');
lines.push('\t\t\t\tBase,');
lines.push('\t\t\t\t"zh_CN",');
lines.push('\t\t\t);');
lines.push(`\t\t\tmainGroup = ${mainGroup};`);
lines.push(`\t\t\tproductRefGroup = ${productsGroup} /* Products */;`);
lines.push('\t\t\tprojectDirPath = "";');
lines.push('\t\t\tprojectRoot = "";');
lines.push('\t\t\ttargets = (');
lines.push(`\t\t\t\t${targetId} /* LTX */,`);
lines.push('\t\t\t);');
lines.push('\t\t};');
lines.push('/* End PBXProject section */');
lines.push('');
lines.push('/* Begin PBXResourcesBuildPhase section */');
lines.push(`\t\t${resourcesPhase} /* Resources */ = {`);
lines.push('\t\t\tisa = PBXResourcesBuildPhase;');
lines.push('\t\t\tbuildActionMask = 2147483647;');
lines.push('\t\t\tfiles = (');
for (const f of resources) lines.push(`\t\t\t\t${buildFile[f]} /* ${f} in Resources */,`);
lines.push('\t\t\t);');
lines.push('\t\t\trunOnlyForDeploymentPostprocessing = 0;');
lines.push('\t\t};');
lines.push('/* End PBXResourcesBuildPhase section */');
lines.push('');
lines.push('/* Begin PBXSourcesBuildPhase section */');
lines.push(`\t\t${sourcesPhase} /* Sources */ = {`);
lines.push('\t\t\tisa = PBXSourcesBuildPhase;');
lines.push('\t\t\tbuildActionMask = 2147483647;');
lines.push('\t\t\tfiles = (');
for (const f of sources) lines.push(`\t\t\t\t${buildFile[f]} /* ${f} in Sources */,`);
lines.push('\t\t\t);');
lines.push('\t\t\trunOnlyForDeploymentPostprocessing = 0;');
lines.push('\t\t};');
lines.push('/* End PBXSourcesBuildPhase section */');
lines.push('');

const projSettings = (debug) => {
  const common = [
    'ALWAYS_SEARCH_USER_PATHS = NO;',
    'ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = YES;',
    'CLANG_ANALYZER_NONNULL = YES;',
    'CLANG_ENABLE_MODULES = YES;',
    'CLANG_ENABLE_OBJC_ARC = YES;',
    'COPY_PHASE_STRIP = NO;',
    'ENABLE_STRICT_OBJC_MSGSEND = YES;',
    'GCC_C_LANGUAGE_STANDARD = gnu17;',
    'GCC_NO_COMMON_BLOCKS = YES;',
    'IPHONEOS_DEPLOYMENT_TARGET = 15.4;',
    'MTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;',
    'SDKROOT = iphoneos;',
    'SWIFT_EMIT_LOC_STRINGS = YES;',
  ];
  if (debug) {
    common.push('DEBUG_INFORMATION_FORMAT = dwarf;');
    common.push('ENABLE_TESTABILITY = YES;');
    common.push('GCC_OPTIMIZATION_LEVEL = 0;');
    common.push('GCC_PREPROCESSOR_DEFINITIONS = ("DEBUG=1", "$(inherited)");');
    common.push('MTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;');
    common.push('ONLY_ACTIVE_ARCH = YES;');
    common.push('SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG $(inherited)";');
    common.push('SWIFT_OPTIMIZATION_LEVEL = "-Onone";');
  } else {
    common.push('DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";');
    common.push('ENABLE_NS_ASSERTIONS = NO;');
    common.push('MTL_ENABLE_DEBUG_INFO = NO;');
    common.push('SWIFT_COMPILATION_MODE = wholemodule;');
    common.push('VALIDATE_PRODUCT = YES;');
  }
  return common;
};

const targetSettings = [
  'ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;',
  'ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;',
  'CODE_SIGN_STYLE = Automatic;',
  'CURRENT_PROJECT_VERSION = 1;',
  'ENABLE_PREVIEWS = YES;',
  'GENERATE_INFOPLIST_FILE = NO;',
  'INFOPLIST_FILE = LTX/Info.plist;',
  'LD_RUNPATH_SEARCH_PATHS = ("$(inherited)", "@executable_path/Frameworks");',
  'MARKETING_VERSION = 1.0;',
  'PRODUCT_BUNDLE_IDENTIFIER = com.local.ltx;',
  'PRODUCT_NAME = "$(TARGET_NAME)";',
  'SWIFT_VERSION = 5.0;',
  'TARGETED_DEVICE_FAMILY = "1,2";',
];

lines.push('/* Begin XCBuildConfiguration section */');
for (const [cfgId, name, isProj, isDebug] of [
  [projDebug, 'Debug', true, true],
  [projRelease, 'Release', true, false],
  [targetDebug, 'Debug', false, true],
  [targetRelease, 'Release', false, false],
]) {
  lines.push(`\t\t${cfgId} /* ${name} */ = {`);
  lines.push('\t\t\tisa = XCBuildConfiguration;');
  lines.push('\t\t\tbuildSettings = {');
  for (const s of (isProj ? projSettings(isDebug) : targetSettings)) lines.push('\t\t\t\t' + s);
  lines.push('\t\t\t};');
  lines.push(`\t\t\tname = ${name};`);
  lines.push('\t\t};');
}
lines.push('/* End XCBuildConfiguration section */');
lines.push('');
lines.push('/* Begin XCConfigurationList section */');
for (const [listId, label, debugId, releaseId] of [
  [projCfgList, 'PBXProject "LTX"', projDebug, projRelease],
  [targetCfgList, 'PBXNativeTarget "LTX"', targetDebug, targetRelease],
]) {
  lines.push(`\t\t${listId} /* Build configuration list for ${label} */ = {`);
  lines.push('\t\t\tisa = XCConfigurationList;');
  lines.push('\t\t\tbuildConfigurations = (');
  lines.push(`\t\t\t\t${debugId} /* Debug */,`);
  lines.push(`\t\t\t\t${releaseId} /* Release */,`);
  lines.push('\t\t\t);');
  lines.push('\t\t\tdefaultConfigurationIsVisible = 0;');
  lines.push('\t\t\tdefaultConfigurationName = Release;');
  lines.push('\t\t};');
}
lines.push('/* End XCConfigurationList section */');
lines.push('\t};');
lines.push(`\trootObject = ${projectId} /* Project object */;`);
lines.push('}');

fs.mkdirSync(path.join(ROOT, PROJ), { recursive: true });
fs.writeFileSync(path.join(ROOT, PROJ, 'project.pbxproj'), lines.join('\n') + '\n', 'utf8');
console.log('written', path.join(ROOT, PROJ, 'project.pbxproj'), fs.statSync(path.join(ROOT, PROJ, 'project.pbxproj')).size, 'bytes');
