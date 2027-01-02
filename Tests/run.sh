#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/tests
if [[ $(uname -s) == Darwin ]]; then
  export MACOSX_DEPLOYMENT_TARGET=26.0
  # Check app-only callers too. Parsing alone cannot catch a missing argument label.
  swiftc -swift-version 5 -target arm64-apple-macosx26.0 -module-name Kairo -typecheck \
    -import-objc-header Sources/Bridging.h -I Vendor/include Sources/*.swift
fi
bash -n release.sh
./Tests/distribution.sh
bash -n setup.sh
zsh -n build.sh
zsh Tests/replace.zsh
bash -n Distribution/source.sh
./Tests/setup.sh
bash -n Benchmarks/run.sh
bash -n Benchmarks/profile.sh
bash Tests/profile.sh
bash -n Benchmarks/performance.sh
swiftc -frontend -parse Benchmarks/*.swift
swiftc -swift-version 5 -strict-concurrency=complete -warnings-as-errors -parse-as-library Sources/{NoteSession,StudySession,StudyReader,Conversation,CommandPlan,LiveCheck,Performance,RecognitionTurn,VoiceGeneration,SingleUse,ActionScope,LocalSearch,ResultReview,Routine,PermissionReply,Dictation,FileQuery,FinderRequest,SearchIntent,PersonalMemory,PersonalIntent,WorkspaceIntent,Workspace,WorkflowPlan,WorkflowRun,PracticePreview,AutoRoute,Text,Commands}.swift Tests/CommandFlow.swift Tests/Workflow.swift Tests/Study.swift Tests/NoteTests.swift -o build/tests/flow
./build/tests/flow
swiftc -frontend -parse Sources/*.swift
swiftc -frontend -parse -D PROBE Sources/*.swift
swiftc -swift-version 5 Sources/{Conversation,Performance,RecognitionTurn,VoiceGeneration,SingleUse,TargetPolicy,RecipientPolicy,ActivityLabel,LocalSearch,ResultReview,ActionScope,PersonalMemory,PersonalIntent,WorkspaceIntent,Workspace,WorkflowPlan,WorkflowRun,PracticePreview,AutoRoute,LocalChat,PermissionReply,Dictation,FileQuery,FinderRequest,SearchIntent,Commands,Endpoint,Routine,Service,Store,Text,Prompt}.swift Tests/Support.swift Tests/FileQueries.swift Tests/main.swift -o build/tests/core
./build/tests/core
swiftc -swift-version 5 -warnings-as-errors -parse-as-library Sources/{PracticeSession,PracticeTake}.swift Tests/Practice.swift -o build/tests/practice
./build/tests/practice
swiftc -swift-version 5 -strict-concurrency=complete -warnings-as-errors -parse-as-library Sources/LiveCheck.swift Tests/LiveCheckTests.swift -o build/tests/live
./build/tests/live
if [[ ${1:-} != --swift-only ]]; then
  for file in UI/{app,core,doc,library,practice,live,workflow,evidence,notes,writing,study}.js Pilot/pilot.js; do node --check "$file"; done
  node Tests/study.js
  node Tests/notes.js
fi
