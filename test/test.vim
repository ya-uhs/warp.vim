" warp.vim test suite - run with: vim -N -u test/vimrc -es -S test/test.vim

let s:results = expand('<sfile>:h') . '/results.txt'

function! s:visible(lines) abort
  return map(copy(a:lines), {_, l -> substitute(l, '^/\d\+ ', '', '')})
endfunction

function! s:goto(name) abort
  call cursor(1, 1)
  return search('\V' . escape(a:name, '\') . '\$', 'cW')
endfunction

" ---- sandbox
let s:root = tempname()
call mkdir(s:root . '/a/sub', 'p')
call mkdir(s:root . '/b', 'p')
for s:f in ['foo.sv', 'bar.sv', 'test_a.sv', 'test_b.sv', 'test_c.sv']
  call writefile(['content of ' . s:f], s:root . '/a/' . s:f)
endfor

" ---- 1. rendering: ../ first, dirs before files, sorted
call warp#open(s:root . '/a')
call assert_equal('warp', &filetype, 'filetype')
call assert_equal('acwrite', &buftype, 'buftype')
let s:vis = s:visible(getline(1, '$'))
call assert_equal(['../', 'sub/', 'bar.sv', 'foo.sv', 'test_a.sv', 'test_b.sv', 'test_c.sv'],
      \ s:vis, 'initial listing')

" ---- 2. <CR> opens a file, - returns and focuses it
call assert_true(s:goto('foo.sv') > 0, 'find foo.sv')
call warp#enter()
call assert_equal(s:root . '/a/foo.sv', expand('%:p'), 'enter opens file')
call warp#open_parent()
call assert_equal('warp', &filetype, 'back to warp')
call assert_equal('foo.sv', s:visible([getline('.')])[0], 'cursor on foo.sv')

" ---- 3. <CR> on a directory, - focuses the dir we came from
call assert_true(s:goto('sub/') > 0, 'find sub/')
call warp#enter()
call assert_equal(s:root . '/a/sub', b:warp_dir, 'entered sub')
call warp#open_parent()
call assert_equal(s:root . '/a', b:warp_dir, 'back in a')
call assert_equal('sub/', s:visible([getline('.')])[0], 'cursor on sub/')

" ---- 4. single rename by editing the line
call assert_true(s:goto('foo.sv') > 0)
call setline('.', substitute(getline('.'), 'foo\.sv', 'foo_core.sv', ''))
write
call assert_false(filereadable(s:root . '/a/foo.sv'), 'foo.sv gone')
call assert_true(filereadable(s:root . '/a/foo_core.sv'), 'foo_core.sv exists')
call assert_equal(['content of foo.sv'], readfile(s:root . '/a/foo_core.sv'), 'content kept')

" ---- 5. bulk rename with :%s
%s/test_/tb_/
write
for s:x in ['a', 'b', 'c']
  call assert_false(filereadable(s:root . '/a/test_' . s:x . '.sv'), 'test_' . s:x . ' gone')
  call assert_true(filereadable(s:root . '/a/tb_' . s:x . '.sv'), 'tb_' . s:x . ' exists')
endfor

" ---- 6. dd + u restores the line, then :w applies nothing
let s:before = len(getline(1, '$'))
call assert_true(s:goto('bar.sv') > 0)
normal! dd
call assert_equal(s:before - 1, len(getline(1, '$')), 'dd removed line')
normal! u
call assert_equal(s:before, len(getline(1, '$')), 'u restored line')
write
call assert_true(filereadable(s:root . '/a/bar.sv'), 'bar.sv untouched after undo')

" ---- 7. dd + :w deletes
call assert_true(s:goto('bar.sv') > 0)
normal! dd
write
call assert_false(filereadable(s:root . '/a/bar.sv'), 'bar.sv deleted')

" ---- 8. yy in one dir, p in another, :w copies
call assert_true(s:goto('tb_a.sv') > 0)
normal! yy
call warp#open(s:root . '/b')
call assert_equal(s:root . '/b', b:warp_dir, 'in b')
normal! p
write
call assert_true(filereadable(s:root . '/b/tb_a.sv'), 'copied to b')
call assert_true(filereadable(s:root . '/a/tb_a.sv'), 'source kept in a')
call assert_equal(['content of test_a.sv'], readfile(s:root . '/b/tb_a.sv'), 'copy content')

" ---- 9. paste same line again in the same dir under a new name = duplicate
call assert_true(s:goto('tb_a.sv') > 0)
normal! yyp
call setline('.', substitute(getline('.'), 'tb_a\.sv', 'tb_a_copy.sv', ''))
write
call assert_true(filereadable(s:root . '/b/tb_a_copy.sv'), 'in-dir duplicate')
call assert_true(filereadable(s:root . '/b/tb_a.sv'), 'original still there')

" ---- 10. create file and directory by typing new lines
call append(line('$'), ['new.txt', 'newdir/'])
write
call assert_true(filereadable(s:root . '/b/new.txt'), 'new file created')
call assert_true(isdirectory(s:root . '/b/newdir'), 'new dir created')

" ---- 11. rename onto a file created outside the buffer is refused at apply
" (a file created after the listing was rendered is not in the buffer, so
" the duplicate check cannot catch it - the apply-time existence check must)
call writefile(['external'], s:root . '/b/external.txt')
call assert_true(s:goto('new.txt') > 0, 'find new.txt')
call setline('.', substitute(getline('.'), 'new\.txt', 'external.txt', ''))
write
call assert_true(filereadable(s:root . '/b/new.txt'), 'rename source restored')
call assert_equal(['external'], readfile(s:root . '/b/external.txt'),
      \ 'existing target not overwritten')
edit!

" ---- 12. duplicate names in the buffer abort the whole save
call assert_true(s:goto('new.txt') > 0, 'find new.txt again')
call setline('.', substitute(getline('.'), 'new\.txt', 'tb_a_copy.sv', ''))
write
call assert_true(filereadable(s:root . '/b/new.txt'), 'nothing applied on duplicate')
edit!

" ---- 13. swap two names in one save (two-phase rename)
call writefile(['one'], s:root . '/b/one.txt')
call writefile(['two'], s:root . '/b/two.txt')
edit!
let s:l1 = s:goto('one.txt')
let s:l2 = s:goto('two.txt')
call assert_true(s:l1 > 0 && s:l2 > 0, 'find one.txt and two.txt')
call setline(s:l1, substitute(getline(s:l1), 'one\.txt', 'two.txt', ''))
call setline(s:l2, substitute(getline(s:l2), 'two\.txt', 'one.txt', ''))
write
call assert_equal(['two'], readfile(s:root . '/b/one.txt'), 'swap: one.txt has two')
call assert_equal(['one'], readfile(s:root . '/b/two.txt'), 'swap: two.txt has one')

" ---- 14. empty directory delete works; non-empty is skipped (no prompt in -es)
call assert_true(s:goto('newdir/') > 0)
normal! dd
write
call assert_false(isdirectory(s:root . '/b/newdir'), 'empty dir deleted')
call warp#open(s:root . '/a')
call assert_true(s:goto('sub/') > 0)
call writefile(['x'], s:root . '/a/sub/keep.txt')
normal! dd
write
call assert_true(isdirectory(s:root . '/a/sub'), 'non-empty dir survives without confirm')
call assert_true(filereadable(s:root . '/a/sub/keep.txt'), 'its content survives')
edit!

" ---- 15. copy a directory recursively
call assert_true(s:goto('sub/') > 0)
normal! yy
call warp#open(s:root . '/b')
normal! p
write
call assert_true(isdirectory(s:root . '/b/sub'), 'dir copied')
call assert_true(filereadable(s:root . '/b/sub/keep.txt'), 'dir contents copied')

" ---- 16. visual block edit (prefix several names via <C-v>)
call warp#open(s:root . '/a')
let s:l1 = s:goto('tb_a.sv')
call assert_true(s:l1 > 0)
execute "normal! \<C-v>2jIx_"
write
for s:x in ['a', 'b', 'c']
  call assert_true(filereadable(s:root . '/a/x_tb_' . s:x . '.sv'), 'block rename x_tb_' . s:x)
endfor

" ---- 17. :Warp command
execute 'Warp' fnameescape(s:root)
call assert_equal(s:root, b:warp_dir, ':Warp opens the dir')
let s:vis = s:visible(getline(1, '$'))
call assert_equal(['../', 'a/', 'b/'], s:vis, 'root listing')

" ---- 18. hidden files: hidden by default, g. toggles
call writefile(['h'], s:root . '/a/.hidden.sv')
call warp#open(s:root . '/a')
call assert_equal(-1, index(s:visible(getline(1, '$')), '.hidden.sv'),
      \ 'dotfile hidden by default')
call warp#toggle_hidden()
call assert_true(index(s:visible(getline(1, '$')), '.hidden.sv') >= 0,
      \ 'dotfile shown after toggle')
call warp#toggle_hidden()
call assert_equal(-1, index(s:visible(getline(1, '$')), '.hidden.sv'),
      \ 'dotfile hidden again')

" ---- 19. an open buffer follows a rename
execute 'edit' fnameescape(s:root . '/a/x_tb_a.sv')
call assert_false(&modified)
call warp#open(s:root . '/a')
call assert_true(s:goto('x_tb_a.sv') > 0, 'find x_tb_a.sv')
call setline('.', substitute(getline('.'), 'x_tb_a\.sv', 'y_tb_a.sv', ''))
write
call assert_true(filereadable(s:root . '/a/y_tb_a.sv'), 'renamed on disk')
call assert_equal(-1, bufnr('^' . s:root . '/a/x_tb_a.sv' . '$'),
      \ 'old-name buffer gone')
call assert_true(bufnr('^' . s:root . '/a/y_tb_a.sv' . '$') > 0,
      \ 'buffer follows the rename')

" ---- 20. move in one save: dd in a, p in b, :w in b
call warp#open(s:root . '/a')
call assert_true(s:goto('y_tb_a.sv') > 0)
normal! dd
call warp#open(s:root . '/b')
normal! p
write
call assert_true(filereadable(s:root . '/b/y_tb_a.sv'), 'moved into b')
call assert_false(filereadable(s:root . '/a/y_tb_a.sv'), 'gone from a')
call warp#open(s:root . '/a')
write
call assert_false(&modified, 'source buffer clean after its save')
call assert_true(filereadable(s:root . '/b/y_tb_a.sv'), 'still in b')

" ---- 21. saving the dd side first does not delete a pasted entry
call warp#open(s:root . '/a')
call assert_true(s:goto('x_tb_b.sv') > 0)
normal! dd
call warp#open(s:root . '/b')
normal! p
call warp#open(s:root . '/a')
write
call assert_true(filereadable(s:root . '/a/x_tb_b.sv'),
      \ 'not deleted while pasted elsewhere')
call warp#open(s:root . '/b')
write
call assert_true(filereadable(s:root . '/b/x_tb_b.sv'), 'move completed from b')
call assert_false(filereadable(s:root . '/a/x_tb_b.sv'), 'source gone after move')

" ---- report
if empty(v:errors)
  call writefile(['OK'], s:results)
  qall!
else
  call writefile(v:errors, s:results)
  cquit!
endif
