" warp.vim - syntax (conceals the entry id prefix, highlights directories)

if exists('b:current_syntax')
  finish
endif

syntax match warpId /^\/\d\+ / conceal
syntax match warpDir /^\%(\/\d\+ \)\=.\{-}\/$/ contains=warpId

highlight default link warpDir Directory

let b:current_syntax = 'warp'
