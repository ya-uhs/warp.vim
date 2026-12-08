" warp.vim - syntax (conceals the entry id prefix, highlights directories)

if exists('b:current_syntax')
  finish
endif

syntax match warpId /^\/\d\+ / conceal
syntax match warpDir /^\%(\/\d\+ \)\=.\{-}\/$/ contains=warpId

" Flat view: the directory part of a relative path.
syntax match warpPath /\%(^\/\d\+ \)\@<=.*\/\ze[^\/]\+$/

highlight default link warpDir Directory
highlight default link warpPath Comment

let b:current_syntax = 'warp'
