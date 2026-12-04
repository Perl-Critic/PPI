#!/usr/bin/perl

# Tokenizer and lexer cases found by PCL (Perl to Common Lisp,
# https://github.com/Percolisp/pcl), one row per case, each checked against
# what perl itself does with the snippet.  The upstream copy of PCL's
# docs/ppi-bug-report.t; PCL's catalogue (docs/ppi-upstream-bugs.md) has a
# section per case, and every TODO below names that section.
#
# Each row states the complete parse perl's reading of the snippet calls for.
# A row still inside a TODO block is a case this PPI gets wrong.  A fix
# removes the TODO block of exactly the rows it fixes.  Rows marked
# "(control)" are the neighbouring spelling PPI already gets right.  The
# comments describe PPI as it was when their rows were added, so beside a
# row whose TODO block is gone they describe a bug that has since been fixed.

use lib 't/lib';
use PPI::Test::pragmas;
use utf8;
use Test::More tests => 725 + ( $ENV{AUTHOR_TESTING} ? 1 : 0 );

use PPI             ();
use PPI::Test::Tree qw( test_document test_statement );

our $TODO;

# The descriptions below are UTF-8 (use utf8), and several snippets name
# variables in non-ASCII letters that their diagnostics print.
binmode $_, ':utf8'
  for Test::More->builder->output,
  Test::More->builder->failure_output,
  Test::More->builder->todo_output;

# ── Bug 1: double dereference $$$ref is mis-tokenized as the PID var $$ ────────
#
# $$$ref means ${ ${ $ref } } (a double scalar deref).  Compare $$ref, which PPI
# correctly gives as Cast '$' + Symbol '$ref'.  For $$$ref PPI instead emits the
# special process-ID variable $$ (PPI::Token::Magic) + Symbol '$ref', so the
# extra dereference is lost and there is no PID variable in this code at all.
test_statement '$$$ref', q{
	Token::Cast    $
	Token::Cast        $
	Token::Symbol      $ref
};

# ── Bug 1b: $${EXPR} — the same mis-lex, plus a STRUCTURE error on the braces ──
#
# $${$ref} means ${ ${$ref} }.  PPI emits Magic '$$' again, and then — because
# the braces follow what it believes is a variable — structures them as a
# PPI::Structure::Subscript, i.e. a hash key.  Compare ${$ref}, which PPI
# correctly gives as Cast '$' + PPI::Structure::Block.  A consumer that repairs
# only the Magic still has a subscript with no base in front of it.
test_statement '$${$ref}', q{
	Token::Cast            $
	Token::Cast                $
	Structure::Block
	    Token::Structure       {
	    Statement
	        Token::Symbol          $ref
	    Token::Structure       }
};

# ── Bug 2: C99 hex-float literal 0x1.8p+1 is split into 5 tokens ───────────────
#
# Perl 5.22+ accepts hex floating-point literals; 0x1.8p+1 == 3.0 is ONE number.
# PPI splits it into  Number::Hex '0x1' + Number::Float '.8' + Word 'p' +
# Operator '+' + Number '1'.
test_statement 'my $n = 0x1.8p+1;', q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 $n
	    Token::Operator               =
	    Token::Number::Float          0x1.8p+1
	    Token::Structure              ;
};

# ── Bug 3: 7%-3 mis-tokenized as the magic hash %- (modulo operator lost) ──────
#
# `%-`/`%+` are the named-capture magic *hashes*; they only ever appear in term
# position.  In `7%-3` the `%` follows a term (7) so it is the modulo operator
# and `-3` is its operand — exactly what PPI gives for the spaced form `7 % -3`.
# PPI instead emits Magic `%-`, losing the `%` operator.
test_statement '7%-3', q{
	Token::Number    7
	Token::Operator      %
	Token::Number        -3
};

# ── Bug 4: for ${*$f} (LIST) {} — LEXER DIES ("Illegal state in 'for' …") ──────
#
# A block-deref lvalue as the foreach loop variable is valid Perl (it aliases
# the glob's scalar slot per iteration):
#
#   $ perl -e 'no strict "refs"; my $f = "v"; for ${*$f} (5,11,33) { print "$v " }'
#   5 11 33
#
# (It appears in perl's own test suite: t/op/for.t, the low-refcount-package-var
# assert/SEGV regression test.)  PPI::Document->new returns undef on it —
# not a mis-tokenization but a hard lexer failure:
#   Lexer failed: Illegal state in 'for' compound statement
# Plain `for $x (…)` is fine; `foreach ${*$f} (…)` fails identically, as does
# the construct buried anywhere in a larger document (the whole parse dies).
test_document 'no strict "refs"; my $f = "v"; for ${*$f} (5,11,33) { print }',
  q{
	Statement::Include
	    Token::Word                  no
	    Token::Word                      strict
	    Token::Quote::Double             "refs"
	    Token::Structure                 ;
	Statement::Variable
	    Token::Word                  my
	    Token::Symbol                    $f
	    Token::Operator                  =
	    Token::Quote::Double             "v"
	    Token::Structure                 ;
	Statement::Compound
	    Token::Word                  for
	    Token::Cast                      $
	    Structure::Block
	        Token::Structure             {
	        Statement
	            Token::Cast                  *
	            Token::Symbol                    $f
	        Token::Structure             }
	    Structure::List
	        Token::Structure             (
	        Statement
	            Token::Number                5
	            Token::Operator              ,
	            Token::Number                11
	            Token::Operator              ,
	            Token::Number                33
	        Token::Structure             )
	    Structure::Block
	        Token::Structure             {
	        Statement
	            Token::Word                  print
	        Token::Structure             }
};

# ── Bug 5: a VARIABLE declaration's attribute is not a Token::Attribute ────────
#
# `my $x : shared = 1;` is valid Perl (prints 1).  PPI produces a
# PPI::Token::Attribute for the same syntax on a SUB (`sub f : lvalue {…}`),
# but inside a PPI::Statement::Variable the attribute run comes back as a bare
# Operator ':' plus ordinary Words — indistinguishable from an unrelated
# expression fragment, so a consumer that supports `my $x <trailing expr>`
# silently takes ": shared = 1" as that expression.
test_statement 'my $x : shared = 1;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $x
	    Token::Operator           :
	    Token::Attribute          shared
	    Token::Operator           =
	    Token::Number             1
	    Token::Structure          ;
};

# ── Bug 6: ${ PUNCTUATION } is a variable, but lexes as Cast + Block ───────────
#
# Perl's ${ NAME } accepts a punctuation name, so @{+} IS the magic array @+
# (and ${!} is $!, %{+} is %+):
#
#   $ perl -e '"ab" =~ /(a)/; print "@{+}"'
#   1 1
#
# PPI already folds the caret spelling (@{^CAPTURE} is one Magic token), but
# leaves the punctuation ones as Cast + Block{lone Operator}.  A
# deref block holding exactly one Operator token can never be an expression, so
# the fold is unambiguous.
test_statement '@{+}', q{
	Token::Magic  @{+}
};

# ── Bug 7: `for` takes only [my] $scalar, and swallows the rest of the file ────
#
# Both of these are valid Perl — `for \my %e (@l)` (under the refaliasing
# feature, 5.22+) and `for my ($q, $r) (@l)` (n-at-a-time, 5.36+).  PPI's
# loop-variable slot accepts neither, and unlike bug 4 it does not fail loudly:
# the Statement::Compound keeps ONLY the keyword (and the `my`, where there is
# one), and the rest of the construct plus every following
# statement up to the next ';' is swallowed into one flat sibling statement.  So
# a consumer sees a `for` with no list and no block, and loses unrelated code
# with it.  (Compare `for my $q (@l) { A() } print "x";`, which parses into two
# statements as expected.)
test_document 'for my ($q, $r) (@l) { A() } print "x";', q{
	Statement::Compound
	    Token::Word                       for
	    Token::Word                           my
	    Structure::List
	        Token::Structure                  (
	        Statement
	            Token::Symbol                     $q
	            Token::Operator                   ,
	            Token::Symbol                     $r
	        Token::Structure                  )
	    Structure::List
	        Token::Structure                  (
	        Statement
	            Token::Symbol                     @l
	        Token::Structure                  )
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Word                       A
	            Structure::List
	                Token::Structure                  (
	                Token::Structure                  )
	        Token::Structure                  }
	Statement
	    Token::Word                       print
	    Token::Quote::Double                  "x"
	    Token::Structure                      ;
};

# ── Bug 8: /PATTERN/ after a paren-less WORD is read as division ───────────────
#
# After the name of a declared sub that is not a known unary operator, perl
# expects a TERM, so the `/` starts a match against $_ (after an undeclared
# bareword it reads the `/` as division, and `ok /x/, "d";` alone is a syntax
# error, which is why the snippet below declares ok):
#
#   $ perl -e 'sub ok { print "ok(@_)\n" } $_ = "aa"; ok /a/, "desc"'
#   ok(1 desc)
#   $ perl -e '$_ = "aa"; print /a/, "\n"'      # print, a core list operator
#   1
#
# PPI already gets this right after `grep`, `return`, `(` and `=`, but after any
# other Word it emits Operator '/' + Word + Operator '/' — i.e. two divisions —
# so the match, and the whole argument list with it, is lost.  A consumer cannot
# recover it: the pattern's own text has been re-tokenized as code.
TODO: {
	local $TODO =
	  'PCL §11: /PATTERN/ after a paren-less WORD is tokenized as division';
	test_document 'sub ok { 1 } ok /x/, "d";', q{
		Statement::Sub
		    Token::Word                sub
		    Token::Word                    ok
		    Structure::Block
		        Token::Structure           {
		        Statement
		            Token::Number              1
		        Token::Structure           }
		Statement
		    Token::Word                ok
		    Token::Regexp::Match           /x/
		    Token::Operator                ,
		    Token::Quote::Double           "d"
		    Token::Structure               ;
	};
}

# The statement MODIFIERS are the same bug and the same fix: `if` and `unless`
# are right, `while` and `until` are not.  Their damage is worse than `ok`'s,
# because a `(…)` group inside the pattern puts PPI back in term position — so
# the CLOSING delimiter starts a match of its own and swallows the rest of the
# FILE into one token.
# (The modifiers are builtins that take an operand: fixed with PCL §71.)
test_document q{
	1 while /(a+b?)x/g;
	print "next\n";
}, q{
	Statement
	    Token::Number             1
	    Token::Word                   while
	    Token::Regexp::Match          /(a+b?)x/g
	    Token::Structure              ;
	Statement
	    Token::Word               print
	    Token::Quote::Double          "next\n"
	    Token::Structure              ;
};
test_statement '1 while /b(?{$n++})c/g;', q{
	Token::Number         1
	Token::Word               while
	Token::Regexp::Match      /b(?{$n++})c/g
	Token::Structure          ;
};

# The control: `if` is the same grammatical position and PPI reads it right.
test_statement '1 if /(a+b?)x/;', q{
	Token::Number         1
	Token::Word               if
	Token::Regexp::Match      /(a+b?)x/
	Token::Structure          ;
};

# Bug 8b: the damage CASCADES, and it manufactures tokens that were never
# written.  Having passed the closing `/` PPI is back in TERM position, so the
# NEXT `/` opens a match that runs to the one after it — two adjacent `ok /…/`
# statements collapse into ONE, with the second `ok` buried inside a
# Regexp::Match token, and everything after them swallowed as well.
TODO: {
	local $TODO =
	  'PCL §11: /PATTERN/ after a paren-less WORD is tokenized as division';
	test_document q{
		sub ok { 1 }
		$_ = 'aaabccc';
		 ok /a+b?c+/, "one";
		 ok /a*b?c*/, "two";
		print "done\n";
	}, q{
		Statement::Sub
		    Token::Word                sub
		    Token::Word                    ok
		    Structure::Block
		        Token::Structure           {
		        Statement
		            Token::Number              1
		        Token::Structure           }
		Statement
		    Token::Magic               $_
		    Token::Operator                =
		    Token::Quote::Single           'aaabccc'
		    Token::Structure               ;
		Statement
		    Token::Word                ok
		    Token::Regexp::Match           /a+b?c+/
		    Token::Operator                ,
		    Token::Quote::Double           "one"
		    Token::Structure               ;
		Statement
		    Token::Word                ok
		    Token::Regexp::Match           /a*b?c*/
		    Token::Operator                ,
		    Token::Quote::Double           "two"
		    Token::Structure               ;
		Statement
		    Token::Word                print
		    Token::Quote::Double           "done\n"
		    Token::Structure               ;
	};
}

# …and the pattern text between the two delimiters is tokenized as CODE, so a
# `*` inside the SECOND pattern becomes a typeglob SYMBOL that appears nowhere
# in the source.  A consumer that repairs `)*name` (bug 9) will faithfully
# rewrite it, splicing a space into the middle of a regular expression.
TODO: {
	local $TODO =
	  'PCL §11: /PATTERN/ after a paren-less WORD is tokenized as division';
	test_document q{
		sub ok { 1 }
		$_ = 'aaabccc';
		 ok /a+b?c+/, "one";
		 ok /a*b?c*/, "two";
	}, q{
		Statement::Sub
		    Token::Word                sub
		    Token::Word                    ok
		    Structure::Block
		        Token::Structure           {
		        Statement
		            Token::Number              1
		        Token::Structure           }
		Statement
		    Token::Magic               $_
		    Token::Operator                =
		    Token::Quote::Single           'aaabccc'
		    Token::Structure               ;
		Statement
		    Token::Word                ok
		    Token::Regexp::Match           /a+b?c+/
		    Token::Operator                ,
		    Token::Quote::Double           "one"
		    Token::Structure               ;
		Statement
		    Token::Word                ok
		    Token::Regexp::Match           /a*b?c*/
		    Token::Operator                ,
		    Token::Quote::Double           "two"
		    Token::Structure               ;
	};
}

# Bug 8c: the worst spelling of the same manufacture.  When the pattern starts
# with a QUOTE-LIKE LETTER, the token PPI builds after reading the `/` as
# division is a quote-like OPERATOR, and it swallows the closing delimiter and
# the rest of the file inside itself — so there is no closing-`/` token at all
# for a consumer to find.  perl reads `ok /q*/, "four";` as a match of `q*`
# against $_ (with Test::More's ok, it prints "ok 1 - four").  The class of the
# manufactured token follows the LETTER: `m`/`s`/`y`/`tr` give a Regexp:: token
# instead of a Quote:: one, so a consumer cannot even key on one class.  `x` is
# not a quote-like letter, but `ok /x*/` is no control: PPI lexes it as Word,
# Operator(*) and a Regexp::Match that runs to the end of the file.
TODO: {
	local $TODO =
	  'PCL §11: /PATTERN/ after a paren-less WORD is tokenized as division';
	for my $letter (qw( m q qq s y )) {
		test_document qq{
			sub ok { 1 }
			\$_ = "zzz";
			ok /$letter*/, "four";
		}, qq{
			Statement::Sub
			    Token::Word                sub
			    Token::Word                    ok
			    Structure::Block
			        Token::Structure           {
			        Statement
			            Token::Number              1
			        Token::Structure           }
			Statement
			    Token::Magic               \$_
			    Token::Operator                =
			    Token::Quote::Double           "zzz"
			    Token::Structure               ;
			Statement
			    Token::Word                ok
			    Token::Regexp::Match           /$letter*/
			    Token::Operator                ,
			    Token::Quote::Double           "four"
			    Token::Structure               ;
		};
	}
}

# ── Bug 9: `)*name` is lexed as a GLOB instead of multiplication ──────────────
#
# A `*` where a term has just ENDED can only be multiplication; a glob starts
# where a TERM can.  perl agrees:
#
#   $ perl -e 'my ($s,$k)=(0,"ab"); $s += length($k)*length($k); print "$s\n"'
#   4
#
# PPI makes `*length` one Token::Symbol when the previous token ends a term —
# after `)`, `]`, a subscript `}`, a Symbol or a Quote.  With a NUMBER on the
# left (`2*length($k)`) or a single space (`) * length`) it is correct, which is
# what makes this easy to miss.  A consumer sees `Word List Symbol List` and has
# no way back: the multiplication is gone.
test_statement '$s += length($k)*length($k);', q{
	Token::Symbol              $s
	Token::Operator                +=
	Token::Word                    length
	Structure::List
	    Token::Structure           (
	    Statement::Expression
	        Token::Symbol              $k
	    Token::Structure           )
	Token::Operator                *
	Token::Word                    length
	Structure::List
	    Token::Structure           (
	    Statement::Expression
	        Token::Symbol              $k
	    Token::Structure           )
	Token::Structure               ;
};

# ── Bug 10: parsing depends on $/ — a trailing __END__ gains a newline ────────
#
# `$/` is the input-record separator for READING; it has no business affecting
# how source text is tokenized.  With `$/` undef (slurp mode — what code that
# has just read the source with `local $/` leaves behind), a document whose last
# line is `__END__`/`__DATA__` comes back one byte longer: serialize is no
# longer the identity, and the DATA section gains a line the file never had.
{
	my $src     = "# c\n__END__\n";
	my $slurped = do { local $/; PPI::Document->new( \$src )->serialize };
	is $slurped, $src,
	  'serialize round-trips a trailing __END__ section regardless of $/';
}

# ── Bug 11: <FH> / <glob> after a list operator or a block is lexed as < … > ──
#
# `<…>` in TERM position is a readline/glob wherever that position comes from.
# perl:
#
#   $ echo x | perl -e 'print <STDIN>'
#   x
#
# PPI gets it right after `=` and after a comma, and wrong after a
# list-operator Word (`sort <STDIN>`, `print <STDIN>`) or after a closing brace
# it took for the end of a term (`map { $h{$_}++ } <op/*>`), where it emits
# Operator('<') … Operator('>') — a comparison chain.  This is the same
# operator-vs-term error as bugs 8 and 9, in the third direction.
test_statement 'sort <STDIN>;', q{
	Token::Word                 sort
	Token::QuoteLike::Readline      <STDIN>
	Token::Structure                ;
};
#
# THE CASCADE, which is the expensive half: once `>` has been taken for an
# operator, the NEXT `/` is in term position too, so it starts a match — and
# an unterminated one swallows the rest of the statement.
#
#   $ perl -e 'open(my $f,"<","/etc/hostname"); my $x = 1 ? <$f> // "" : ""; print $x'
#   <the first line of /etc/hostname>
#
test_statement 'my $x = $ok ? <$f> // "" : "";', q{
	Statement::Variable
	    Token::Word                     my
	    Token::Symbol                       $x
	    Token::Operator                     =
	    Token::Symbol                       $ok
	    Token::Operator                     ?
	    Token::QuoteLike::Readline          <$f>
	    Token::Operator                     //
	    Token::Quote::Double                ""
	    Token::Operator                     :
	    Token::Quote::Double                ""
	    Token::Structure                    ;
};
test_statement 'my $x = $ok ? <$f> / 2 : 0;', q{
	Statement::Variable
	    Token::Word                     my
	    Token::Symbol                       $x
	    Token::Operator                     =
	    Token::Symbol                       $ok
	    Token::Operator                     ?
	    Token::QuoteLike::Readline          <$f>
	    Token::Operator                     /
	    Token::Number                       2
	    Token::Operator                     :
	    Token::Number                       0
	    Token::Structure                    ;
};
#
# THE CASCADE IS WORSE WHEN THE BODY IS A GLOB PATTERN, because the `/` that
# starts the match is INSIDE the diamond — so the closing `>` is swallowed too,
# and the match runs on to the next `/`, which is usually lines away:
#
#   $ ls ./nope-*-xyz ; perl -e 'my @f = sort <./nope-*-xyz>; print "ok\n"'
#   ok
#
# `sort <./nope-*-xyz>; print "y"; print "z";` is FOUR tokens to PPI, the last
# of them a Regexp::Match holding both prints.
test_statement 'my @f = sort <./nope-*-xyz>;', q{
	Statement::Variable
	    Token::Word                     my
	    Token::Symbol                       @f
	    Token::Operator                     =
	    Token::Word                         sort
	    Token::QuoteLike::Readline          <./nope-*-xyz>
	    Token::Structure                    ;
};
test_document 'my @f = sort <./a-*>; print "y";', q{
	Statement::Variable
	    Token::Word                     my
	    Token::Symbol                       @f
	    Token::Operator                     =
	    Token::Word                         sort
	    Token::QuoteLike::Readline          <./a-*>
	    Token::Structure                    ;
	Statement
	    Token::Word                     print
	    Token::Quote::Double                "y"
	    Token::Structure                    ;
};

# ── Bug 12: `)` followed by -1 swallows the operator into a negative NUMBER ───
#
#   $ perl -e 'print( (1+2)-1 )'
#   2
#
# After `)` a term has ENDED, so `-` is an operator.  PPI emits Number('-1'),
# and the subtraction is gone: the consumer sees two adjacent terms.  With a
# space (`(1+2) - 1`) it is correct, which is what makes it easy to miss.
test_statement 'my $x = (1+2)-1;', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $x
	    Token::Operator                    =
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Number                  1
	            Token::Operator                +
	            Token::Number                  2
	        Token::Structure               )
	    Token::Operator                    -
	    Token::Number                      1
	    Token::Structure                   ;
};

# ── Bug 13: perl 5.40's `^^` (logical XOR) is two `^` operators ───────────────
#
# 5.40 added `^^`.  PPI emits Operator('^') twice, which reads as two bitwise
# XORs in a row, something perl rejects as a syntax error (`$a ^ ^ $b`).
test_statement 'my $r = $a ^^ $b;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $r
	    Token::Operator           =
	    Token::Symbol             $a
	    Token::Operator           ^^
	    Token::Symbol             $b
	    Token::Structure          ;
};

# ── Bug 14: a SUBSCRIPT after a deref / a KV slice gets the wrong structure ───
#
# `${$r}[0]` is element 0 of @$r and `%h{...}` (5.20+) is a key/value slice: the
# bracketed part SUBSCRIPTS what precedes it.  PPI builds Structure::Constructor
# (an anonymous arrayref) and Structure::Block (a code block) instead — while
# the sibling `@h{...}` correctly gets a Structure::Subscript.
test_statement 'my $v = ${$r}[0];', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $v
	    Token::Operator                    =
	    Token::Cast                        $
	    Structure::Block
	        Token::Structure               {
	        Statement
	            Token::Symbol                  $r
	        Token::Structure               }
	    Structure::Subscript
	        Token::Structure               [
	        Statement::Expression
	            Token::Number                  0
	        Token::Structure               ]
	    Token::Structure                   ;
};

# ── Bug 15: `finally {…}` is not part of the try statement, and eats the next ─
#
# With `use feature 'try'` in scope, `try {…} catch (VAR) {…} finally {…}` is
# ONE self-terminating statement.  PPI builds a Statement::Compound for the
# try/catch part and stops; `finally {…}` starts an unterminated statement that
# then swallows everything up to the next `;` — here, a whole assertion.
test_document q{
	use feature 'try';
	try { foo(); } catch ($e) { bar($e); } finally { baz(); }
	is($x, 1, 'desc');
}, q{
	Statement::Include
	    Token::Word                            use
	    Token::Word                                feature
	    Token::Quote::Single                       'try'
	    Token::Structure                           ;
	Statement::Compound
	    Token::Word                            try
	    Structure::Block
	        Token::Structure                       {
	        Statement
	            Token::Word                            foo
	            Structure::List
	                Token::Structure                       (
	                Token::Structure                       )
	            Token::Structure                           ;
	        Token::Structure                       }
	    Token::Word                                catch
	    Structure::List
	        Token::Structure                       (
	        Statement::Expression
	            Token::Symbol                          $e
	        Token::Structure                       )
	    Structure::Block
	        Token::Structure                       {
	        Statement
	            Token::Word                            bar
	            Structure::List
	                Token::Structure                       (
	                Statement::Expression
	                    Token::Symbol                          $e
	                Token::Structure                       )
	            Token::Structure                           ;
	        Token::Structure                       }
	    Token::Word                                finally
	    Structure::Block
	        Token::Structure                       {
	        Statement
	            Token::Word                            baz
	            Structure::List
	                Token::Structure                       (
	                Token::Structure                       )
	            Token::Structure                           ;
	        Token::Structure                       }
	Statement
	    Token::Word                            is
	    Structure::List
	        Token::Structure                       (
	        Statement::Expression
	            Token::Symbol                          $x
	            Token::Operator                        ,
	            Token::Number                          1
	            Token::Operator                        ,
	            Token::Quote::Single                   'desc'
	        Token::Structure                       )
	    Token::Structure                           ;
};

# ── Bug 16: a call to a sub named `x` is lexed as the repetition operator ────
#
# `x` is both an operator and a legal sub name, and perl decides by asking
# whether a complete TERM precedes it.  After a list operator there is none, so
# `print x(), "|\n"` calls x() — PPI counts the Word `print` as a term and
# emits Operator(x), which reads as "print $_ repeated () times".
test_document 'sub x { "PKG" } print x(), "|\n";', q{
	Statement::Sub
	    Token::Word                       sub
	    Token::Word                           x
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Quote::Double              "PKG"
	        Token::Structure                  }
	Statement
	    Token::Word                       print
	    Token::Word                           x
	    Structure::List
	        Token::Structure                  (
	        Token::Structure                  )
	    Token::Operator                       ,
	    Token::Quote::Double                  "|\n"
	    Token::Structure                      ;
};

# ── Bug 16b: the same `x` STARTING a statement ──────────────────────────────
#
# `x` is INFIX, so a statement cannot begin with it — yet PPI begins one with it
# whenever the previous token is a sub definition's closing brace, which is
# exactly how a sub named `x` is called with neither parens nor arguments.
# perl's own t/op/lexsub.t writes this twice, as `{ state sub x {…} x }` and
# as `{ my sub x {…} x }`.
test_document 'sub x { print "PKG\n" } x', q{
	Statement::Sub
	    Token::Word                       sub
	    Token::Word                           x
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Word                       print
	            Token::Quote::Double                  "PKG\n"
	        Token::Structure                  }
	Statement
	    Token::Word                       x
};
test_document 'my sub x { print "LEX\n" } x', q{
	Statement::Sub
	    Token::Word                       my
	    Token::Word                           sub
	    Token::Word                           x
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Word                       print
	            Token::Quote::Double                  "LEX\n"
	        Token::Structure                  }
	Statement
	    Token::Word                       x
};

# The `;` spelling proves the intent: one added semicolon and PPI lexes the
# very same `x` as the Word it is.
test_document 'sub x { print "PKG\n" }; x', q{
	Statement::Sub
	    Token::Word                       sub
	    Token::Word                           x
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Word                       print
	            Token::Quote::Double                  "PKG\n"
	        Token::Structure                  }
	Statement::Null
	    Token::Structure                  ;
	Statement
	    Token::Word                       x
};

# ── Bug 17: only one of perl's three ways to enable `try` is recognised ──────
#
# `use feature 'try'`, `use experimental 'try'` and the version bundles
# `use v5.40` / `use 5.040` all enable the same feature in perl.  PPI knows only
# the first, so under the other two the construct lexes like the no-pragma case:
# ONE unterminated statement that swallows the statement after it.
test_document q{
	use v5.40;
	try { foo(); } catch ($e) { bar($e); }
	is($x, 1, 'desc');
}, q{
	Statement::Include
	    Token::Word                            use
	    Token::Number::Version                     v5.40
	    Token::Structure                           ;
	Statement::Compound
	    Token::Word                            try
	    Structure::Block
	        Token::Structure                       {
	        Statement
	            Token::Word                            foo
	            Structure::List
	                Token::Structure                       (
	                Token::Structure                       )
	            Token::Structure                           ;
	        Token::Structure                       }
	    Token::Word                                catch
	    Structure::List
	        Token::Structure                       (
	        Statement::Expression
	            Token::Symbol                          $e
	        Token::Structure                       )
	    Structure::Block
	        Token::Structure                       {
	        Statement
	            Token::Word                            bar
	            Structure::List
	                Token::Structure                       (
	                Statement::Expression
	                    Token::Symbol                          $e
	                Token::Structure                       )
	            Token::Structure                           ;
	        Token::Structure                       }
	Statement
	    Token::Word                            is
	    Structure::List
	        Token::Structure                       (
	        Statement::Expression
	            Token::Symbol                          $x
	            Token::Operator                        ,
	            Token::Number                          1
	            Token::Operator                        ,
	            Token::Quote::Single                   'desc'
	        Token::Structure                       )
	    Token::Structure                           ;
};
test_document q{
	use experimental 'try';
	try { foo(); } catch ($e) { bar($e); }
	is($x, 1, 'desc');
}, q{
	Statement::Include
	    Token::Word                            use
	    Token::Word                                experimental
	    Token::Quote::Single                       'try'
	    Token::Structure                           ;
	Statement::Compound
	    Token::Word                            try
	    Structure::Block
	        Token::Structure                       {
	        Statement
	            Token::Word                            foo
	            Structure::List
	                Token::Structure                       (
	                Token::Structure                       )
	            Token::Structure                           ;
	        Token::Structure                       }
	    Token::Word                                catch
	    Structure::List
	        Token::Structure                       (
	        Statement::Expression
	            Token::Symbol                          $e
	        Token::Structure                       )
	    Structure::Block
	        Token::Structure                       {
	        Statement
	            Token::Word                            bar
	            Structure::List
	                Token::Structure                       (
	                Statement::Expression
	                    Token::Symbol                          $e
	                Token::Structure                       )
	            Token::Structure                           ;
	        Token::Structure                       }
	Statement
	    Token::Word                            is
	    Structure::List
	        Token::Structure                       (
	        Statement::Expression
	            Token::Symbol                          $x
	            Token::Operator                        ,
	            Token::Number                          1
	            Token::Operator                        ,
	            Token::Quote::Single                   'desc'
	        Token::Structure                       )
	    Token::Structure                           ;
};

# …and it must not answer about a feature it was not asked about: the
# experimental branch returns `signatures => 0` for ANY argument list, so this
# turns OFF the signatures the line before switched on.
{
	my $doc = PPI::Document->new(
		\"use feature 'signatures';\nuse experimental 'try';\n" );
	my ( undef, $experimental ) = @{ $doc->find('PPI::Statement::Include') };
	is_deeply $experimental->feature_mods, { try => 'perl' },
	  "use experimental 'try' enables try and says nothing about signatures";
}

# ── Bug 20: a term-initial `~~` is lexed as the smart-match operator ─────────
# `~~` is the smart match only where an operator may stand.  Where a TERM is
# expected perl reads two complements — `~(~$x)`, the scalar-context idiom
# (`~~3.7` is 3, `~~"abc"` stays "abc") that perl's own t/op/bop.t asserts
# twice.  PPI gives one Operator token in every position, so a statement that
# starts an argument with it has a binary operator with no left operand.  (PPI
# makes this term-or-not decision for `x` and for `/PATTERN/`, though not
# everywhere correctly: see bugs 8 and 16.)
test_statement 'is(~~$y, 3);', q{
	Token::Word                is
	Structure::List
	    Token::Structure           (
	    Statement::Expression
	        Token::Operator            ~
	        Token::Operator            ~
	        Token::Symbol              $y
	        Token::Operator            ,
	        Token::Number              3
	    Token::Structure           )
	Token::Structure               ;
};

# ── Bug 21: a filetest after a SCALAR filehandle is split into `-` + WORD ────
# `print FILEHANDLE LIST` takes a bareword, a scalar or a block as the handle,
# and a leading `-X` in the LIST is ONE filetest operator in all three (perl
# -MO=Deparse agrees).  PPI gets the bareword right and splits the scalar and
# block forms into Operator('-') + Word('e') — a subtraction of a call.  There
# is no competing reading to protect: `-e` cannot be a binary operator at all,
# and `$n -e $b` is a perl syntax error.  Adjacency is the discriminator —
# `print $fh - e $f` really IS a subtraction printed to STDOUT,
# `$fh - $f->e` (perl -MO=Deparse), and perl honours the space.
test_statement 'print $fh -e $f;', q{
	Token::Word       print
	Token::Symbol         $fh
	Token::Operator       -e
	Token::Symbol         $f
	Token::Structure      ;
};

# The block-handle form splits the same way…
test_statement 'print {$x} -e $f;', q{
	Token::Word            print
	Structure::Block
	    Token::Structure       {
	    Statement
	        Token::Symbol          $x
	    Token::Structure       }
	Token::Operator            -e
	Token::Symbol              $f
	Token::Structure           ;
};

# …while the BAREWORD handle already lexes correctly — the inverse that shows
# the two paths disagree about the same operator.
test_statement 'print STDERR -e $f;', q{
	Token::Word       print
	Token::Word           STDERR
	Token::Operator       -e
	Token::Symbol         $f
	Token::Structure      ;
};

# ── Bug 22: a `$` scalar with a NON-ASCII name splits into Cast + Word ───────
# perl has allowed unicode identifiers since 5.8.  PPI reads them for every
# sigil except `$`: PPI/Token/Unknown.pm's `$` branch tests /[a-z_]/i where its
# `*`, `%`, `&` and `@` siblings test /[\w:]/.  The name itself is fine — once
# the token is classed Symbol, PPI::Token::Symbol consumes it with
# m/\G([\w:\']+)/gc.
test_document qq{
	use utf8;
	\$\x{ff38} = 1;
}, q{
	Statement::Include
	    Token::Word           use
	    Token::Word               utf8
	    Token::Structure          ;
	Statement
	    Token::Symbol:        "\$\x{ff38}"
	    Token::Operator           =
	    Token::Number             1
	    Token::Structure          ;
};

# The same name under `%` lexes correctly — the inverse that shows the two
# paths disagree about the same identifier.
test_document qq{
	use utf8;
	%\x{ff38} = ();
}, q{
	Statement::Include
	    Token::Word               use
	    Token::Word                   utf8
	    Token::Structure              ;
	Statement
	    Token::Symbol:            "%\x{ff38}"
	    Token::Operator               =
	    Structure::List
	        Token::Structure          (
	        Token::Structure          )
	    Token::Structure              ;
};

# Second-order: because the lexer sees a bareword, the subscript that follows
# is built as a BLOCK (and `[…]` as an anonymous-array constructor), so the
# statement is not a subscripted variable at all.
test_document qq{
	use utf8;
	\$\x{ff38}{a} = 1;
}, q{
	Statement::Include
	    Token::Word                    use
	    Token::Word                        utf8
	    Token::Structure                   ;
	Statement
	    Token::Symbol:                 "\$\x{ff38}"
	    Structure::Subscript
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	        Token::Structure               }
	    Token::Operator                    =
	    Token::Number                      1
	    Token::Structure                   ;
};

# Same bug, worse consequence: a non-ASCII FOREACH loop variable makes the LEXER
# fail the whole document ("Illegal state in 'foreach' compound statement"),
# because the foreach-slot state machine sees the Cast the `$` split produced
# where it expects a Symbol.  `for (my $X=0;...)` and `while (my $X = ...)`
# don't fail the document, though their variable is still a Cast and a Word.
# PPI::Document->new returns undef, so no repair is possible.
test_document qq{
	use utf8;
	for my \$\x{ff29} (1,2) { 1 }
}, q{
	Statement::Include
	    Token::Word                  use
	    Token::Word                      utf8
	    Token::Structure                 ;
	Statement::Compound
	    Token::Word                  for
	    Token::Word                      my
	    Token::Symbol:                   "\$\x{ff29}"
	    Structure::List
	        Token::Structure             (
	        Statement
	            Token::Number                1
	            Token::Operator              ,
	            Token::Number                2
	        Token::Structure             )
	    Structure::Block
	        Token::Structure             {
	        Statement
	            Token::Number                1
	        Token::Structure             }
};

# ── Bug 24: a PUNCTUATION-named array is split into Cast + Operator ───────────
#
# perl lets any punctuation character name a global, and real code writes them:
# t/re/subst.t:346 is `ok( ! @?, 'parsing of split subst with comment' );`.
# PPI's %MAGIC has entries for four punctuation arrays (@-, @+, @*, @_), and
# its Symbol name regex is word-bounded, so every OTHER punctuation name falls
# through to the `@` CAST branch and the next character is tokenized alone.
#
# It is not a missing feature: in valid perl a `@` Cast is only ever followed by
# `$`, `{` or an identifier, so `Cast + Operator` is a parse of no legal program
# at all.  perl accepts @? @! @. @/ @~ @^ @& @% @= @< @> (probed on 5.28 to
# 5.42).
test_statement '@? = (1,2);', q{
	Token::Magic               @?
	Token::Operator                =
	Structure::List
	    Token::Structure           (
	    Statement::Expression
	        Token::Number              1
	        Token::Operator            ,
	        Token::Number              2
	    Token::Structure           )
	Token::Structure               ;
};

# The documented siblings prove the intent — @- and @+ ARE single Magic tokens,
# so the name rule is an enumeration where perl has a character class.
test_statement 'my $n = scalar(@!);', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $n
	    Token::Operator                    =
	    Token::Word                        scalar
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Magic                   @!
	        Token::Structure               )
	    Token::Structure                   ;
};

# The `%` sigil is worse, because there is no Cast to notice: `keys %?` comes
# out as Word(keys) Operator(%) Operator(?), i.e. a modulus of nothing.  perl
# decides by POSITION, and the surprise is which way it goes:
#
#   $ perl -e 'sub f { 7 } print f % 3, "\n"'
#   7                        # `%3, "\n"` is the HASH %3, passed to f
#   $ perl -e 'sub f { 7 } print f() % 3, "\n"'
#   1                        # after `)` a term has ended: modulo
test_statement 'my @k = keys %?;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             @k
	    Token::Operator           =
	    Token::Word               keys
	    Token::Magic              %?
	    Token::Structure          ;
};

# ── Bug 25: `-name` after a token that ENDS A TERM is one negative-bareword ───
#
# The third sibling of bugs 12 (`)*name`) and 15 (`)-1`).  After a `)` a term
# has ended, so `-` is binary minus; the negative-bareword string form can only
# start where a TERM can.  perl -MO=Deparse gives `length($s) - length($t)` for
# `length($s)-length($t)` (with the constants below it folds everything to 2).
# A space fixes the lexing, and PPI already makes exactly this operator-vs-term
# decision correctly for `x` and for `/PATTERN/`.
test_statement 'my $z = length("abc")-length("a");', q{
	Statement::Variable
	    Token::Word                       my
	    Token::Symbol                         $z
	    Token::Operator                       =
	    Token::Word                           length
	    Structure::List
	        Token::Structure                  (
	        Statement::Expression
	            Token::Quote::Double              "abc"
	        Token::Structure                  )
	    Token::Operator                       -
	    Token::Word                           length
	    Structure::List
	        Token::Structure                  (
	        Statement::Expression
	            Token::Quote::Double              "a"
	        Token::Structure                  )
	    Token::Structure                      ;
};

# The spaced spelling proves the intent: the SAME source with one blank added
# lexes the way perl reads both of them.
test_statement 'my $z = length("abc") - length("a");', q{
	Statement::Variable
	    Token::Word                       my
	    Token::Symbol                         $z
	    Token::Operator                       =
	    Token::Word                           length
	    Structure::List
	        Token::Structure                  (
	        Statement::Expression
	            Token::Quote::Double              "abc"
	        Token::Structure                  )
	    Token::Operator                       -
	    Token::Word                           length
	    Structure::List
	        Token::Structure                  (
	        Statement::Expression
	            Token::Quote::Double              "a"
	        Token::Structure                  )
	    Token::Structure                      ;
};

# ── Bug 26: a glob named by PUNCTUATION or DIGITS is split into two tokens ────
#
# perl names a glob with whatever names a variable, and punctuation and digits
# name variables, so `*-`, `*!` and `*1` are globs.  perl's own test suite
# writes them: `*X = *-;` (t/re/reg_namedcapture.t:18) aliases the
# named-capture hash, `local *a = *1;` (t/re/subst.t:951) aliases $1.
#
#   $ perl -e '"X"=~/(?<X>X)/; our %X; *X = *-; print keys %X'
#   X
#
# PPI::Token::Symbol's name is word-bounded, so only `*word` is a Symbol; the
# rest arrive as Operator('*') + Operator/Number.  Same class as bug 24
# (`@?` → Cast + Operator), one sigil over.
test_document 'our %X; *X = *-;', q{
	Statement::Variable
	    Token::Word           our
	    Token::Symbol             %X
	    Token::Structure          ;
	Statement
	    Token::Symbol         *X
	    Token::Operator           =
	    Token::Symbol             *-
	    Token::Structure          ;
};
test_statement 'local *a = *1;', q{
	Statement::Variable
	    Token::Word           local
	    Token::Symbol             *a
	    Token::Operator           =
	    Token::Symbol             *1
	    Token::Structure          ;
};

# Two more spellings of the same bug.  `*^R` is perl's caret convention for the
# glob named chr(18) — the one `$^R` reads — so it is three tokens, not two:
#
#   $ perl -e 'our $s = "V"; *^R = *s; print $^R'
#   V
#
# and `*]` (t/op/tie_fetch_count.t:189) is the glob whose scalar slot is `$]`,
# where PPI hands the bracket over as a Token::Structure parked in a
# PPI::Statement::UnmatchedBrace.
test_statement '*^R = *g;', q{
	Token::Symbol     *^R
	Token::Operator       =
	Token::Symbol         *g
	Token::Structure      ;
};
test_statement 'tie my $v => "main", *];', q{
	Token::Word           tie
	Token::Word               my
	Token::Symbol             $v
	Token::Operator           =>
	Token::Quote::Double      "main"
	Token::Operator           ,
	Token::Symbol             *]
	Token::Structure          ;
};

# And the SIGIL spelling, where NEITHER token is an Operator: `$@` is a
# variable, so `*@` is the glob that holds it — but `@` is also a sigil, so PPI
# makes both tokens Casts.  perl's t/op/local.t:824 is `local *@;`.
#
#   $ perl -e 'eval { die "b\n" }; { local *@; } print "kept=[$@]"'
#   kept=[b
#   ]
test_statement 'local *@;', q{
	Statement::Variable
	    Token::Word           local
	    Token::Symbol             *@
	    Token::Structure          ;
};

# ── Bug 27: ->symbol answers `%x` for the `$x` in `*$x{SLOT}` ────────────────
# NOT a mis-tokenization — the token stream for `*$x{SCALAR}` is right
# (Cast(*) Symbol($x) Structure::Subscript({SCALAR})).  It is ->symbol, the
# method documented to return "the ACTUAL symbol this token refers to", which
# resolves `$foo{…}` to `%foo` UNLESS a cast trumps the braces — and its cast
# set is `qw{ $ @ % }`, so `*` is missing.  But `*$x{SCALAR}` is perl's
# glob-slot syntax, `*{$x}{SCALAR}`, whose operand is the SCALAR $x:
#
#   $ perl -e 'our $n = "g"; *{$n} = \10; print ${*$n{SCALAR}}'
#   10
#
# and `*$x[0]{…}` is not valid perl at all, so braces after a `*` cast are
# never an element access.  Five sites in core Carp.pm depend on it
# (`*$_{HASH}`, `${*$_{SCALAR}}`), plus t/op/filetest.t, t/op/stat.t,
# t/op/gv.t and t/uni/parser.t.  One-token fix: add `*` to
# %cast_which_trumps_braces in PPI/Token/Symbol.pm.
{
	my $doc = PPI::Document->new( \'my $x = *$a{SCALAR};' );
	my ($symbol) = grep { $_->isa('PPI::Token::Symbol') && $_->content eq '$a' }
	  $doc->tokens;
	is $symbol->symbol, '$a',
	  '`$a` under a `*` cast is the SCALAR $a — the glob-slot operand';
}
{
	my $doc = PPI::Document->new( \'return *$_{HASH};' );
	my ($symbol) =
	  grep { $_->isa('PPI::Token::Magic') && $_->content eq '$_' } $doc->tokens;
	is $symbol->symbol, '$_',
	  '`$_` under a `*` cast is $_, not %_ (core Carp.pm:34)';
}

# ── Bug 28: `$x.2` — the `.` is absorbed into a Number::Float ────────────────
#
# The fourth sibling of bugs 12 (`)*name`), 15 (`)-1`) and 25 (`)-name`), and
# the same operator-vs-term decision.  perl starts a number at `.` only where a
# TERM is expected; after a complete term the `.` is concatenation, so `$_.2` is
# `$_ . 2` (perl -MO=Deparse gives `$_ . '2'`).  PPI leaves NO operator in the
# stream at all, so a consumer sees two juxtaposed terms.  A space or a
# non-digit on the right fixes it — the bug needs the digit adjacent.
test_statement 'my $x = $_.2;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $x
	    Token::Operator           =
	    Token::Magic              $_
	    Token::Operator           .
	    Token::Number             2
	    Token::Structure          ;
};
test_statement 'my $z = $y[1].3;', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $z
	    Token::Operator                    =
	    Token::Symbol                      $y
	    Structure::Subscript
	        Token::Structure               [
	        Statement::Expression
	            Token::Number                  1
	        Token::Structure               ]
	    Token::Operator                    .
	    Token::Number                      3
	    Token::Structure                   ;
};

# The spaced spelling proves the intent: the SAME source with one blank added
# lexes the way perl reads both of them.
test_statement 'my $x = $_ . 2;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $x
	    Token::Operator           =
	    Token::Magic              $_
	    Token::Operator           .
	    Token::Number             2
	    Token::Structure          ;
};

# …and the NEGATIVE, which PPI gets right and must keep getting right: where a
# TERM is expected, `.5` really is the number one half.
test_statement 'my $x = .5;', q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 $x
	    Token::Operator               =
	    Token::Number::Float          .5
	    Token::Structure              ;
};

# ── Bug 29: a DEREFERENCE as the foreach loop variable fails the LEXER ────────
#
# Besides a plain scalar, perl accepts a scalar dereference as the foreach loop
# variable (not just any lvalue: `for $h{a} (...)` is a syntax error), which
# aliases a symbol-ref target for the loop's duration; perl's own t/op/for.t
# uses `for ${*$f} (5,11,33)`:
#   our $z = 7; my $f = "z"; no strict "refs";
#   for $$f (5,11) { ... }        # perl: aliases $z, restores it afterwards
# PPI does not merely mis-tokenize these — PPI::Document->new returns undef
# ("Lexer failed: Illegal state in 'for' compound statement"), so the WHOLE
# FILE is lost.  The same dereference outside a for head lexes fine, so the
# fault is in the for-compound lexer's loop-variable slot.
test_statement 'for $$f (1,2) { }', q{
	Statement::Compound
	    Token::Word                  for
	    Token::Cast                      $
	    Token::Symbol                    $f
	    Structure::List
	        Token::Structure             (
	        Statement
	            Token::Number                1
	            Token::Operator              ,
	            Token::Number                2
	        Token::Structure             )
	    Structure::Block
	        Token::Structure             {
	        Token::Structure             }
};
test_statement 'for ${$f} (1,2) { }', q{
	Statement::Compound
	    Token::Word                  for
	    Token::Cast                      $
	    Structure::Block
	        Token::Structure             {
	        Statement
	            Token::Symbol                $f
	        Token::Structure             }
	    Structure::List
	        Token::Structure             (
	        Statement
	            Token::Number                1
	            Token::Operator              ,
	            Token::Number                2
	        Token::Structure             )
	    Structure::Block
	        Token::Structure             {
	        Token::Structure             }
};
test_statement 'for ${*$f} (5,11,33) { }', q{
	Statement::Compound
	    Token::Word                  for
	    Token::Cast                      $
	    Structure::Block
	        Token::Structure             {
	        Statement
	            Token::Cast                  *
	            Token::Symbol                    $f
	        Token::Structure             }
	    Structure::List
	        Token::Structure             (
	        Statement
	            Token::Number                5
	            Token::Operator              ,
	            Token::Number                11
	            Token::Operator              ,
	            Token::Number                33
	        Token::Structure             )
	    Structure::Block
	        Token::Structure             {
	        Token::Structure             }
};

# The controls PPI gets right and must keep getting right.
test_statement 'my $x = ${*$f};', q{
	Statement::Variable
	    Token::Word                my
	    Token::Symbol                  $x
	    Token::Operator                =
	    Token::Cast                    $
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Cast                *
	            Token::Symbol                  $f
	        Token::Structure           }
	    Token::Structure               ;
};
test_statement 'for $x (1,2) { }', q{
	Statement::Compound
	    Token::Word                  for
	    Token::Symbol                    $x
	    Structure::List
	        Token::Structure             (
	        Statement
	            Token::Number                1
	            Token::Operator              ,
	            Token::Number                2
	        Token::Structure             )
	    Structure::Block
	        Token::Structure             {
	        Token::Structure             }
};

# ── Bug 29a: a DECLARED REF as the foreach loop variable falls OUT of the
# compound ───────────────────────────────────────────────────────────────────
#
# The same for-compound lexer, one step milder.  `for my \$x (LIST) {…}` (the
# `declared_refs` feature, perl 5.26+) does not fail the lexer — it builds a
# Statement::Compound holding ONLY the two Words and leaves the loop variable,
# the list and the block in a SIBLING PPI::Statement, so the document exists
# and is silently wrong-shaped.  Under `use feature qw(refaliasing
# declared_refs)` perl runs the loop, aliasing $x to each element's referent;
# without those features it refuses to compile it.
test_statement 'for my \$x (\$main::y) { 1 }', q{
	Statement::Compound
	    Token::Word                for
	    Token::Word                    my
	    Token::Cast                    \
	    Token::Symbol                  $x
	    Structure::List
	        Token::Structure           (
	        Statement
	            Token::Cast                \
	            Token::Symbol              $main::y
	        Token::Structure           )
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
};
test_statement 'foreach my \@a (\@main::b) { 1 }', q{
	Statement::Compound
	    Token::Word                foreach
	    Token::Word                    my
	    Token::Cast                    \
	    Token::Symbol                  @a
	    Structure::List
	        Token::Structure           (
	        Statement
	            Token::Cast                \
	            Token::Symbol              @main::b
	        Token::Structure           )
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
};

# The control PPI gets right and must keep getting right: `my` plus a PLAIN
# symbol stays inside the compound.
test_statement 'for my $x (1,2) { 1 }', q{
	Statement::Compound
	    Token::Word                  for
	    Token::Word                      my
	    Token::Symbol                    $x
	    Structure::List
	        Token::Structure             (
	        Statement
	            Token::Number                1
	            Token::Operator              ,
	            Token::Number                2
	        Token::Structure             )
	    Structure::Block
	        Token::Structure             {
	        Statement
	            Token::Number                1
	        Token::Structure             }
};

# ── Bug 30: an indented here-doc's INDENTATION over-counts when the delimiter
#            itself begins with whitespace, or is empty ──────────────────────
#
# perl strips the whitespace standing BEFORE the delimiter TEXT on the
# terminator line.  PPI::Token::HereDoc::_indent takes `^(\s*)` of the WHOLE
# terminator line, so `<<~' EOF'` counts the delimiter's own leading space as
# indentation (and `<<~''` counts the NEWLINE); _is_match_indent then fails and
# the body is left unstripped — or, when the body is indented as far as the
# over-count, it is stripped one character too many.
{
	for my $c (

		# [ source, what heredoc() should give, label ]
		[
			"print <<~' EOF'\n  some data\n   EOF\n",
			"some data\n",
			"<<~' EOF' strips the 2 spaces before the delimiter"
		],
		[
			"print <<~' EOF '\n  some data\n   EOF \n",
			"some data\n",
			"<<~' EOF ' strips the 2 spaces before the delimiter"
		],
		[
			"print <<~\"  EOF\"\n    some data\n      EOF\n",
			"some data\n",
			'<<~"  EOF" strips the 4 spaces before the delimiter'
		],
		[
			"print <<~' EOF'\n   some data\n   EOF\n",
			" some data\n",
			"<<~' EOF' over a 3-space body leaves one space (no over-strip)"
		],
		[
			"print <<~''\n  some data\n  \n",
			"some data\n",
			"<<~'' strips the terminator line's 2 spaces"
		],
	  )
	{
		my ( $src, $want, $label ) = @{$c};
		my $doc = PPI::Document->new( \$src );
		my ($heredoc) = @{ $doc->find('PPI::Token::HereDoc') };
		is join( '', $heredoc->heredoc ), $want, $label;
	}
}

# The CONTROL PPI gets right and must keep getting right: a delimiter with no
# leading whitespace.
{
	my $src       = "print <<~EOF\n  some data\n  EOF\n";
	my $doc       = PPI::Document->new( \$src );
	my ($heredoc) = @{ $doc->find('PPI::Token::HereDoc') };
	is join( '', $heredoc->heredoc ), "some data\n",
	  '<<~EOF strips the terminator line indentation (control)';
}

# The second face of the same bug: serialize() rebuilds each body line as
# `indentation . line`, so the over-count is ADDED and the document grows.
{
	my $src = "print <<~' EOF'\n  some data\n   EOF\n";
	my $doc = PPI::Document->new( \$src );
	is $doc->serialize, $src,
	  "a <<~' EOF' document round-trips through serialize";
}

# ── Bug 31: `sub _ { … }` — the NAME `_` after `sub` is lexed as Token::Magic,
#            so no Statement::Sub is built and the NEXT statement is swallowed ─
#
# `_` is an ordinary subroutine name; it keeps its magic meaning (the stat
# buffer) only as the operand of a filetest, stat or lstat.  PPI classifies it
# as Token::Magic everywhere, and PPI::Lexer's Statement::Sub rule needs a
# Token::Word there, so `sub _ { "x" } print 1;` becomes ONE plain
# PPI::Statement spanning both halves.
test_document 'sub _ { "x" } print 1;', q{
	Statement::Sub
	    Token::Word                       sub
	    Token::Word                           _
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Quote::Double              "x"
	        Token::Structure                  }
	Statement
	    Token::Word                       print
	    Token::Number                         1
	    Token::Structure                      ;
};

# The forward declaration is no Statement::Sub either, though nothing after it
# is swallowed.
test_document 'sub _; print 1;', q{
	Statement::Sub
	    Token::Word           sub
	    Token::Word               _
	    Token::Structure          ;
	Statement
	    Token::Word           print
	    Token::Number             1
	    Token::Structure          ;
};

# The CONTROL: a QUALIFIED name with the same last segment lexes correctly, so
# the trigger really is the bare `_`.
test_document 'sub main::_ { "x" } print 1;', q{
	Statement::Sub
	    Token::Word                       sub
	    Token::Word                           main::_
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Quote::Double              "x"
	        Token::Structure                  }
	Statement
	    Token::Word                       print
	    Token::Number                         1
	    Token::Structure                      ;
};

# ---------------------------------------------------------------------------
# 32.  `$)` under the `signatures` feature  (ppi-upstream-bugs.md 32)
#
# Once the feature is on, PPI decides `$` + `)` from FILE-REGION state rather
# than from "the tokenizer is inside a signature", so the magic variable `$)`
# is split EVERYWHERE -- and the stray `)` reaches the lexer, which uses it to
# close a structure.  `$(` is not affected, and without the pragma `$)` is a
# single Magic token.
test_document q{
	use v5.36;
	my $e = $);
}, q{
	Statement::Include
	    Token::Word                 use
	    Token::Number::Version          v5.36
	    Token::Structure                ;
	Statement::Variable
	    Token::Word                 my
	    Token::Symbol                   $e
	    Token::Operator                 =
	    Token::Magic                    $)
	    Token::Structure                ;
};

# The structural damage: the stray `)` closes blocks that are not closed.
test_document q{
	use v5.36;
	sub f {
	  if (1) {
	    my $x = $)
	  }
	  return 1;
	}
}, q{
	Statement::Include
	    Token::Word                            use
	    Token::Number::Version                     v5.36
	    Token::Structure                           ;
	Statement::Sub
	    Token::Word                            sub
	    Token::Word                                f
	    Structure::Block
	        Token::Structure                       {
	        Statement::Compound
	            Token::Word                            if
	            Structure::Condition
	                Token::Structure                       (
	                Statement::Expression
	                    Token::Number                          1
	                Token::Structure                       )
	            Structure::Block
	                Token::Structure                       {
	                Statement::Variable
	                    Token::Word                            my
	                    Token::Symbol                              $x
	                    Token::Operator                            =
	                    Token::Magic                               $)
	                Token::Structure                       }
	        Statement::Break
	            Token::Word                            return
	            Token::Number                              1
	            Token::Structure                           ;
	        Token::Structure                       }
};

# The CONTROL: `$(` takes the correct branch in the same document.
test_document q{
	use v5.36;
	my $g = $(;
}, q{
	Statement::Include
	    Token::Word                 use
	    Token::Number::Version          v5.36
	    Token::Structure                ;
	Statement::Variable
	    Token::Word                 my
	    Token::Symbol                   $g
	    Token::Operator                 =
	    Token::Magic                    $(
	    Token::Structure                ;
};

# §33 -- a `*` right after a compound statement's block is lexed as an
# OPERATOR when the block's last statement ends in a variable or a subscript
# (`{ $h; }` as much as `{ $h{$_}; }`), although the `}` ends the statement and
# the `*` starts a glob assignment.
test_document q{
	for (1) { $h{$_}; }
	*{"main::x"} = sub { 7 };
}, q{
	Statement::Compound
	    Token::Word                            for
	    Structure::List
	        Token::Structure                       (
	        Statement
	            Token::Number                          1
	        Token::Structure                       )
	    Structure::Block
	        Token::Structure                       {
	        Statement
	            Token::Symbol                          $h
	            Structure::Subscript
	                Token::Structure                       {
	                Statement::Expression
	                    Token::Magic                           $_
	                Token::Structure                       }
	            Token::Structure                           ;
	        Token::Structure                       }
	Statement
	    Token::Cast                            *
	    Structure::Block
	        Token::Structure                       {
	        Statement
	            Token::Quote::Double                   "main::x"
	        Token::Structure                       }
	    Token::Operator                            =
	    Token::Word                                sub
	    Structure::Block
	        Token::Structure                       {
	        Statement
	            Token::Number                          7
	        Token::Structure                       }
	    Token::Structure                           ;
};

# §34 -- after a Float / Exp / Hex number, `-N` is taken as a negative NUMBER
# although the previous token ends a term (the integer tokenizer gets it right:
# `2-0.5` has its Operator).  perl: `1.5-0.5` is 1, `1e3-1` is 999.
test_statement '1.5-0.5;', q{
	Token::Number::Float  1.5
	Token::Operator           -
	Token::Number::Float      0.5
	Token::Structure          ;
};
test_statement '1e3-1;', q{
	Token::Number::Exp  1e3
	Token::Operator         -
	Token::Number           1
	Token::Structure        ;
};

# §35 -- a filetest right after a `BEGIN { … }` block is split into Operator(-)
# + Word, although the block's `}` ends the statement and `-e` starts a new
# one.  perl: `BEGIN { 1 } -e _; print "x\n"` prints x.
test_document 'BEGIN { 1 } -e _; print "x\n";', q{
	Statement::Scheduled
	    Token::Word                BEGIN
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	Statement
	    Token::Operator            -e
	    Token::Magic                   _
	    Token::Structure               ;
	Statement
	    Token::Word                print
	    Token::Quote::Double           "x\n"
	    Token::Structure               ;
};

# §36 -- the `[1]` of a braced element `${a}[1]` is lexed as an anonymous-array
# Constructor, while `${h}{k}` gets a Subscript.  perl: `@a = (1, 2, 3);
# print ${a}[1]` prints 2.
test_document '@a = (1, 2, 3); print ${a}[1];', q{
	Statement
	    Token::Symbol                  @a
	    Token::Operator                    =
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Number                  1
	            Token::Operator                ,
	            Token::Number                  2
	            Token::Operator                ,
	            Token::Number                  3
	        Token::Structure               )
	    Token::Structure                   ;
	Statement
	    Token::Word                    print
	    Token::Cast                        $
	    Structure::Block
	        Token::Structure               {
	        Statement
	            Token::Word                    a
	        Token::Structure               }
	    Structure::Subscript
	        Token::Structure               [
	        Statement::Expression
	            Token::Number                  1
	        Token::Structure               ]
	    Token::Structure                   ;
};

# §37 -- `print({$fh} LIST)`: PPI splits the parens' content into a compound
# statement holding the block plus a second statement (print, say), or makes the
# block an anonymous-hash Constructor followed directly by a term (printf).
# perl: `my $fh = \*STDOUT; print({$fh} "a", "b")` prints ab.
test_statement 'print({$fh} "a", "b");', q{
	Token::Word                    print
	Structure::List
	    Token::Structure               (
	    Statement
	        Structure::Block
	            Token::Structure               {
	            Statement
	                Token::Symbol                  $fh
	            Token::Structure               }
	        Token::Quote::Double           "a"
	        Token::Operator                ,
	        Token::Quote::Double           "b"
	    Token::Structure               )
	Token::Structure                   ;
};
test_statement 'printf({$fh} "%s", 1);', q{
	Token::Word                    printf
	Structure::List
	    Token::Structure               (
	    Statement
	        Structure::Block
	            Token::Structure               {
	            Statement
	                Token::Symbol                  $fh
	            Token::Structure               }
	        Token::Quote::Double           "%s"
	        Token::Operator                ,
	        Token::Number                  1
	    Token::Structure               )
	Token::Structure                   ;
};

# §38 -- a statement that begins with `*$name` after a bare block whose last
# statement ends in a variable or a subscript, as in §33: the `*` is lexed as
# the multiplication Operator.
# perl: `{ $c = $b; } *$o->{A} = 7;` stores into the glob's hash.
test_document q{
	{ $c = $b; }
	*$o->{A} = 1;
}, q{
	Statement::Compound
	    Structure::Block
	        Token::Structure               {
	        Statement
	            Token::Symbol                  $c
	            Token::Operator                    =
	            Token::Symbol                      $b
	            Token::Structure                   ;
	        Token::Structure               }
	Statement
	    Token::Cast                    *
	    Token::Symbol                      $o
	    Token::Operator                    ->
	    Structure::Subscript
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    A
	        Token::Structure               }
	    Token::Operator                    =
	    Token::Number                      1
	    Token::Structure                   ;
};

# §38, the code-sigil twin: `{ 1 while $x; } &$cb(7);` -- perl calls $cb.
test_document q{
	{ 1 while $x; }
	&$cb(7);
}, q{
	Statement::Compound
	    Structure::Block
	        Token::Structure               {
	        Statement
	            Token::Number                  1
	            Token::Word                        while
	            Token::Symbol                      $x
	            Token::Structure                   ;
	        Token::Structure               }
	Statement
	    Token::Cast                    &
	    Token::Symbol                      $cb
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Number                  7
	        Token::Structure               )
	    Token::Structure                   ;
};

# ── Bug 55: a method name, a postfix ++/--, and a subscript's } END A TERM ──
#
#   $ perl -e 'package O; sub w {10} package main; my $o = bless {}, "O";
#              sub w {2} my %h = (a => 5); my $i = 5;
#              print $o->w*w(), " ", $i++*w(), " ", $h{a}%-1, "\n"'
#   20 10 0
#
# After a term perl expects an operator (toke.c: PL_expect is XOPERATOR).  PPI
# knows that for a symbol, a number, a quote and a closing ) or ], but not
# for three other ends of a term: a method name after -> (a Word), a postfix
# ++ or -- (an Operator), and the } of a subscript or of a dereference block.
# After them PPI lexes *w as a glob, %- as the magic hash, .2 and -1 as
# numbers and / as the start of a match.  Rows marked (control) are the
# spellings PPI already reads right and that must keep their meaning.
# a method name ends a term: * multiplies
test_statement '$o->w*w()', q{
	Token::Symbol         $o
	Token::Operator           ->
	Token::Word               w
	Token::Operator           *
	Token::Word               w
	Structure::List
	    Token::Structure      (
	    Token::Structure      )
};

# a method name ends a term: . concatenates
test_statement '$o->name.2', q{
	Token::Symbol    $o
	Token::Operator      ->
	Token::Word          name
	Token::Operator      .
	Token::Number        2
};

# a method name ends a term: - subtracts
test_statement '$o->w-1', q{
	Token::Symbol    $o
	Token::Operator      ->
	Token::Word          w
	Token::Operator      -
	Token::Number        1
};

# a method name ends a term: % is modulo
test_statement '$o->h%-1', q{
	Token::Symbol    $o
	Token::Operator      ->
	Token::Word          h
	Token::Operator      %
	Token::Number        -1
};

# a postfix ++ ends a term: * multiplies
test_statement '$i++*f()', q{
	Token::Symbol         $i
	Token::Operator           ++
	Token::Operator           *
	Token::Word               f
	Structure::List
	    Token::Structure      (
	    Token::Structure      )
};

# a postfix ++ ends a term: / divides
test_statement '$i++ / 2', q{
	Token::Symbol    $i
	Token::Operator      ++
	Token::Operator      /
	Token::Number        2
};

# a postfix ++ ends a term: . concatenates
test_statement '$i++.2', q{
	Token::Symbol    $i
	Token::Operator      ++
	Token::Operator      .
	Token::Number        2
};

# a postfix -- ends a term: % is modulo
test_statement '$i--%-1', q{
	Token::Symbol    $i
	Token::Operator      --
	Token::Operator      %
	Token::Number        -1
};

# a subscript's } ends a term: * multiplies
test_statement '$h{a}*f()', q{
	Token::Symbol              $h
	Structure::Subscript
	    Token::Structure           {
	    Statement::Expression
	        Token::Word                a
	    Token::Structure           }
	Token::Operator                *
	Token::Word                    f
	Structure::List
	    Token::Structure           (
	    Token::Structure           )
};

# a subscript's } ends a term: % is modulo
test_statement '$h{a}%-1', q{
	Token::Symbol              $h
	Structure::Subscript
	    Token::Structure           {
	    Statement::Expression
	        Token::Word                a
	    Token::Structure           }
	Token::Operator                %
	Token::Number                  -1
};

# a chained subscript's } ends a term
test_statement '$x->{a}{b}*f()', q{
	Token::Symbol              $x
	Token::Operator                ->
	Structure::Subscript
	    Token::Structure           {
	    Statement::Expression
	        Token::Word                a
	    Token::Structure           }
	Structure::Subscript
	    Token::Structure           {
	    Statement::Expression
	        Token::Word                b
	    Token::Structure           }
	Token::Operator                *
	Token::Word                    f
	Structure::List
	    Token::Structure           (
	    Token::Structure           )
};

# a dereference block's } ends a term: * multiplies
test_statement '@{$h}*$x', q{
	Token::Cast            @
	Structure::Block
	    Token::Structure       {
	    Statement
	        Token::Symbol          $h
	    Token::Structure       }
	Token::Operator            *
	Token::Symbol              $x
};

# a dereference block's } ends a term: % is modulo
test_statement '${$x}%$y', q{
	Token::Cast            $
	Structure::Block
	    Token::Structure       {
	    Statement
	        Token::Symbol          $x
	    Token::Structure       }
	Token::Operator            %
	Token::Symbol              $y
};

# do BLOCK's } ends a term: * multiplies
test_statement 'do { 1 }*f()', q{
	Token::Word            do
	Structure::Block
	    Token::Structure       {
	    Statement
	        Token::Number          1
	    Token::Structure       }
	Token::Operator            *
	Token::Word                f
	Structure::List
	    Token::Structure       (
	    Token::Structure       )
};

# a block filehandle's } does not end a term: .5 is a number
test_statement 'print {$fh} .5', q{
	Token::Word            print
	Structure::Block
	    Token::Structure       {
	    Statement
	        Token::Symbol          $fh
	    Token::Structure       }
	Token::Number::Float       .5
};

# a prefix ++ opens a term (control)
test_statement '++$i*$x', q{
	Token::Operator  ++
	Token::Symbol        $i
	Token::Operator      *
	Token::Symbol        $x
};

# after a sub body's } a glob starts the statement (control)
test_document 'sub f {} *bar = \&f;', q{
	Statement::Sub
	    Token::Word               sub
	    Token::Word                   f
	    Structure::Block
	        Token::Structure          {
	        Token::Structure          }
	Statement
	    Token::Symbol             *bar
	    Token::Operator               =
	    Token::Cast                   \
	    Token::Symbol                 &f
	    Token::Structure              ;
};

# after a block's } a glob starts the statement (control)
test_document 'if ($x) { } *g = \&f;', q{
	Statement::Compound
	    Token::Word                    if
	    Structure::Condition
	        Token::Structure               (
	        Statement::Expression
	            Token::Symbol                  $x
	        Token::Structure               )
	    Structure::Block
	        Token::Structure               {
	        Token::Structure               }
	Statement
	    Token::Symbol                  *g
	    Token::Operator                    =
	    Token::Cast                        \
	    Token::Symbol                      &f
	    Token::Structure                   ;
};

# after map's block a glob is the list (control)
test_statement 'map { $_ } *STDOUT', q{
	Token::Word           map
	Structure::Block
	    Token::Structure      {
	    Statement
	        Token::Magic          $_
	    Token::Structure      }
	Token::Symbol             *STDOUT
};

# after a scalar filehandle a hash is the list (control)
test_statement 'print $fh %h', q{
	Token::Word    print
	Token::Symbol      $fh
	Token::Symbol      %h
};

# after a plain word a glob is its argument (control)
test_statement 'foo *bar', q{
	Token::Word    foo
	Token::Symbol      *bar
};

# §55, the block-after-block case: a { right after a block's } opens the next
# BLOCK, not a subscript, so a glob after the second block starts the next
# statement (perl-tests/array.t: `{ ... }\n\n{ ... }\n\n*trit = *scile;`).
# a glob after two consecutive blocks starts the next statement
test_document '{ my $y = 1; } { my %h; } *trit = *scile;', q{
	Statement::Compound
	    Structure::Block
	        Token::Structure              {
	        Statement::Variable
	            Token::Word                   my
	            Token::Symbol                     $y
	            Token::Operator                   =
	            Token::Number                     1
	            Token::Structure                  ;
	        Token::Structure              }
	Statement::Compound
	    Structure::Block
	        Token::Structure              {
	        Statement::Variable
	            Token::Word                   my
	            Token::Symbol                     %h
	            Token::Structure                  ;
	        Token::Structure              }
	Statement
	    Token::Symbol                 *trit
	    Token::Operator                   =
	    Token::Symbol                     *scile
	    Token::Structure                  ;
};

# a subscript after a dereference block ends a term: * multiplies (control)
test_statement '${$r}{a}*f()', q{
	Token::Cast                $
	Structure::Block
	    Token::Structure           {
	    Statement
	        Token::Symbol              $r
	    Token::Structure           }
	Structure::Subscript
	    Token::Structure           {
	    Statement::Expression
	        Token::Word                a
	    Token::Structure           }
	Token::Operator                *
	Token::Word                    f
	Structure::List
	    Token::Structure           (
	    Token::Structure           )
};

# §21, after a BLOCK: the } of a block does not end a term, so a ~~ after it
# is two complements.  perl -e 'my $y = 3; my @a = map { $_ } ~~$y; print "@a"'
# prints 3, and so does print {$fh} ~~$y.  After a SCALAR filehandle perl reads
# the smart match (print $fh ~~$y prints the empty string), and after a
# subscript's } too.
# after map's block ~~ is two complements
test_statement 'my @a = map { $_ } ~~$y;', q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 @a
	    Token::Operator               =
	    Token::Word                   map
	    Structure::Block
	        Token::Structure          {
	        Statement
	            Token::Magic              $_
	        Token::Structure          }
	    Token::Operator               ~
	    Token::Operator               ~
	    Token::Symbol                 $y
	    Token::Structure              ;
};

# after a block filehandle ~~ is two complements
test_statement 'print {$fh} ~~$y;', q{
	Token::Word            print
	Structure::Block
	    Token::Structure       {
	    Statement
	        Token::Symbol          $fh
	    Token::Structure       }
	Token::Operator            ~
	Token::Operator            ~
	Token::Symbol              $y
	Token::Structure           ;
};

# after a compound statement's block ~~ is two complements
test_document 'if ($x) { 1 } ~~$y;', q{
	Statement::Compound
	    Token::Word                    if
	    Structure::Condition
	        Token::Structure               (
	        Statement::Expression
	            Token::Symbol                  $x
	        Token::Structure               )
	    Structure::Block
	        Token::Structure               {
	        Statement
	            Token::Number                  1
	        Token::Structure               }
	Statement
	    Token::Operator                ~
	    Token::Operator                    ~
	    Token::Symbol                      $y
	    Token::Structure                   ;
};

# after a scalar filehandle ~~ is the smart match, as perl reads it (control)
test_statement 'print $fh ~~$y;', q{
	Token::Word       print
	Token::Symbol         $fh
	Token::Operator       ~~
	Token::Symbol         $y
	Token::Structure      ;
};

# after a subscript's } ~~ is the smart match (control)
test_statement '$h{a} ~~ @a', q{
	Token::Symbol              $h
	Structure::Subscript
	    Token::Structure           {
	    Statement::Expression
	        Token::Word                a
	    Token::Structure           }
	Token::Operator                ~~
	Token::Symbol                  @a
};

# §24, every punctuation name: perl accepts @X and %X for each of these
# characters in term position (probed 5.40.3, `scalar(@X)` / `scalar(%X)`),
# as it accepts $X.  A @ cast is only ever followed by $, { or a name, so
# there is no second reading; after a term a % is still the modulo operator.
for my $name (
	'@!', '@.', '@/',  '@~', '@&', '@%', '@=', '@<', '@>', '@,',
	'@|', '@@', '@\\', '%?', '%.', '%/', '%~', '%&', '%%', '%=',
	'%<', '%>', '%,',  '%|', '%@', '%\\'
  )
{
	test_statement "my \@k = (scalar($name));", qq{
		Statement::Variable
		    Token::Word                            my
		    Token::Symbol                              \@k
		    Token::Operator                            =
		    Structure::List
		        Token::Structure                       (
		        Statement::Expression
		            Token::Word                            scalar
		            Structure::List
		                Token::Structure                       (
		                Statement::Expression
		                    Token::Magic                           $name
		                Token::Structure                       )
		        Token::Structure                       )
		    Token::Structure                           ;
	};
}

# after a term %= is the assignment operator (control)
test_statement '$x %= 3;', q{
	Token::Symbol     $x
	Token::Operator       %=
	Token::Number         3
	Token::Structure      ;
};

# after a subscript % is modulo, .5 a number (control)
test_statement '$h{a}%.5;', q{
	Token::Symbol              $h
	Structure::Subscript
	    Token::Structure           {
	    Statement::Expression
	        Token::Word                a
	    Token::Structure           }
	Token::Operator                %
	Token::Number::Float           .5
	Token::Structure               ;
};

# after a number % is modulo (control)
test_statement '$z = 7 %.5;', q{
	Token::Symbol         $z
	Token::Operator           =
	Token::Number             7
	Token::Operator           %
	Token::Number::Float      .5
	Token::Structure          ;
};

# a @ before { stays a cast (control)
test_statement 'my $n = @{$r};', q{
	Statement::Variable
	    Token::Word                my
	    Token::Symbol                  $n
	    Token::Operator                =
	    Token::Cast                    @
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Symbol              $r
	        Token::Structure           }
	    Token::Structure               ;
};

# §55, a builtin that takes no operand is a whole TERM: time, wait,
# wantarray, fork, getppid, ... (perl -e 'print time.2' prints the time
# with a 2 appended; `time %.5e1` is a modulo).  After one of them the
# tokenizer is in operator position.
# after time % is modulo
test_statement '$t = time %.5e1;', q{
	Token::Symbol       $t
	Token::Operator         =
	Token::Word             time
	Token::Operator         %
	Token::Number::Exp      .5e1
	Token::Structure        ;
};

# after time . concatenates
test_statement '$t = time.2;', q{
	Token::Symbol     $t
	Token::Operator       =
	Token::Word           time
	Token::Operator       .
	Token::Number         2
	Token::Structure      ;
};

# after wait - subtracts
test_statement '$t = wait-1;', q{
	Token::Symbol     $t
	Token::Operator       =
	Token::Word           wait
	Token::Operator       -
	Token::Number         1
	Token::Structure      ;
};

# after time %~ is modulo of a complement
test_statement '$t = time %~$y;', q{
	Token::Symbol     $t
	Token::Operator       =
	Token::Word           time
	Token::Operator       %
	Token::Operator       ~
	Token::Symbol         $y
	Token::Structure      ;
};

# after time * multiplies
test_statement '$t = time*f();', q{
	Token::Symbol         $t
	Token::Operator           =
	Token::Word               time
	Token::Operator           *
	Token::Word               f
	Structure::List
	    Token::Structure      (
	    Token::Structure      )
	Token::Structure          ;
};

# time before => stays a word (control)
test_statement 'my %h = (time => 1);', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      %h
	    Token::Operator                    =
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Word                    time
	            Token::Operator                =>
	            Token::Number                  1
	        Token::Structure               )
	    Token::Structure                   ;
};

# §24, the caret: perl -e '@^ = (1,2); print scalar(@^)' prints 2.  The
# hash %^, which perl accepts too, is not covered here (see §74); caret
# names such as %^H already are one token.
# `@^` in term position is one Magic token
test_statement 'my @k = (scalar(@^));', q{
	Statement::Variable
	    Token::Word                            my
	    Token::Symbol                              @k
	    Token::Operator                            =
	    Structure::List
	        Token::Structure                       (
	        Statement::Expression
	            Token::Word                            scalar
	            Structure::List
	                Token::Structure                       (
	                Statement::Expression
	                    Token::Magic                           @^
	                Token::Structure                       )
	        Token::Structure                       )
	    Token::Structure                           ;
};

# `%^H` stays one Magic token (control)
test_statement 'my $n = scalar(%^H);', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $n
	    Token::Operator                    =
	    Token::Word                        scalar
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Magic                   %^H
	        Token::Structure               )
	    Token::Structure                   ;
};

# §22 and §35, the rest of the rule.  perl reads a - as the start of a TERM
# (toke.c: PL_expect = XTERM) in two places where PPI's operator context says
# subtraction: in the filehandle slot of print $fh LIST, when whitespace
# stands before the - and none after it (perl -e 'print $fh -1' prints -1 to
# $fh), and after the } of a block that ends a statement or takes a list
# (BEGIN { 1 } -e $f, { 1 } -e $f, sort { $a <=> $b } -1, 2).
# print $fh -1 prints the number -1 to $fh
test_statement 'print $fh -1;', q{
	Token::Word       print
	Token::Symbol         $fh
	Token::Number         -1
	Token::Structure      ;
};

# a filetest after a bare block
test_document '{ 1 } -e $f;', q{
	Statement::Compound
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	Statement
	    Token::Operator            -e
	    Token::Symbol                  $f
	    Token::Structure               ;
};

# a filetest after an END block
test_document 'END { 1 } -e $f;', q{
	Statement::Scheduled
	    Token::Word                END
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	Statement
	    Token::Operator            -e
	    Token::Symbol                  $f
	    Token::Structure               ;
};

# sort BLOCK -1, 2 sorts the number -1
test_statement '@s = sort { $a <=> $b } -1, 2;', q{
	Token::Symbol            @s
	Token::Operator              =
	Token::Word                  sort
	Structure::Block
	    Token::Structure         {
	    Statement
	        Token::Symbol            $a
	        Token::Operator              <=>
	        Token::Symbol                $b
	    Token::Structure         }
	Token::Number                -1
	Token::Operator              ,
	Token::Number                2
	Token::Structure             ;
};

# The controls: a spaced - after the handle, a - after an anonymous sub and a
# - after a subscript stay subtractions.
# print $fh - e $f subtracts a call of e (control)
test_statement 'print $fh - e $f;', q{
	Token::Word       print
	Token::Symbol         $fh
	Token::Operator       -
	Token::Word           e
	Token::Symbol         $f
	Token::Structure      ;
};

# an anonymous sub minus 1 subtracts (control)
test_statement 'my $s = sub { 1 } - 1;', q{
	Statement::Variable
	    Token::Word                my
	    Token::Symbol                  $s
	    Token::Operator                =
	    Token::Word                    sub
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	    Token::Operator                -
	    Token::Number                  1
	    Token::Structure               ;
};

# a subscript minus 1 subtracts (control)
test_statement '$x = $h{a} -1;', q{
	Token::Symbol              $x
	Token::Operator                =
	Token::Symbol                  $h
	Structure::Subscript
	    Token::Structure           {
	    Statement::Expression
	        Token::Word                a
	    Token::Structure           }
	Token::Operator                -
	Token::Number                  1
	Token::Structure               ;
};

# §56 -- the same rule for a /: after the } of a block that opens a
# statement or that grep, map or sort takes, a / starts a match.  perl:
# $_ = "x"; BEGIN { 1 } /x/ and print "m\n" prints m, and
# grep { 1 } /(x)/ is the list of the match's groups.
# a match after a BEGIN block
test_document 'BEGIN { 1 } /x/ and print;', q{
	Statement::Scheduled
	    Token::Word                BEGIN
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	Statement
	    Token::Regexp::Match       /x/
	    Token::Operator                and
	    Token::Word                    print
	    Token::Structure               ;
};

# a match after a bare block
test_document '{ 1 } /x/ and print;', q{
	Statement::Compound
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	Statement
	    Token::Regexp::Match       /x/
	    Token::Operator                and
	    Token::Word                    print
	    Token::Structure               ;
};

# a match after a grep block
test_statement '@a = grep { 1 } /(x)/;', q{
	Token::Symbol          @a
	Token::Operator            =
	Token::Word                grep
	Structure::Block
	    Token::Structure       {
	    Statement
	        Token::Number          1
	    Token::Structure       }
	Token::Regexp::Match       /(x)/
	Token::Structure           ;
};

# The controls: after a subscript, a dereference block and an anonymous sub
# a / divides.
# a subscript divided by 2 (control)
test_statement '$x = $h{a} /2;', q{
	Token::Symbol              $x
	Token::Operator                =
	Token::Symbol                  $h
	Structure::Subscript
	    Token::Structure           {
	    Statement::Expression
	        Token::Word                a
	    Token::Structure           }
	Token::Operator                /
	Token::Number                  2
	Token::Structure               ;
};

# a dereference divided by 2 (control)
test_statement '$x = @{$r} /2;', q{
	Token::Symbol          $x
	Token::Operator            =
	Token::Cast                @
	Structure::Block
	    Token::Structure       {
	    Statement
	        Token::Symbol          $r
	    Token::Structure       }
	Token::Operator            /
	Token::Number              2
	Token::Structure           ;
};

# an anonymous sub divided by 2 (control)
test_statement 'my $s = sub { 1 } / 2;', q{
	Statement::Variable
	    Token::Word                my
	    Token::Symbol                  $s
	    Token::Operator                =
	    Token::Word                    sub
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	    Token::Operator                /
	    Token::Number                  2
	    Token::Structure               ;
};

# §26, more positions of the same bug: after return and local, and in a
# list (the five rows above are after = and at the start).
# *! after return is one glob
test_statement 'return *!;', q{
	Statement::Break
	    Token::Word           return
	    Token::Symbol             *!
	    Token::Structure          ;
};

# *12 after local is one glob
test_statement 'local *12 = sub { 1 };', q{
	Statement::Variable
	    Token::Word                local
	    Token::Symbol                  *12
	    Token::Operator                =
	    Token::Word                    sub
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	    Token::Structure               ;
};

# *- and *+ in a list are globs
test_statement '@a = (*-, *+);', q{
	Token::Symbol              @a
	Token::Operator                =
	Structure::List
	    Token::Structure           (
	    Statement::Expression
	        Token::Symbol              *-
	        Token::Operator            ,
	        Token::Symbol              *+
	    Token::Structure           )
	Token::Structure               ;
};

# The controls: after a term a * multiplies, *$g is a glob dereference, and
# after an unknown word the existing guess stays.
# a scalar times -1 multiplies (control)
test_statement '$x = $y *-1;', q{
	Token::Symbol     $x
	Token::Operator       =
	Token::Symbol         $y
	Token::Operator       *
	Token::Number         -1
	Token::Structure      ;
};

# 2*3 multiplies (control)
test_statement '$x = 2*3;', q{
	Token::Symbol     $x
	Token::Operator       =
	Token::Number         2
	Token::Operator       *
	Token::Number         3
	Token::Structure      ;
};

# *$g is a glob dereference (control)
test_statement '$z = *$g;', q{
	Token::Symbol     $z
	Token::Operator       =
	Token::Cast           *
	Token::Symbol         $g
	Token::Structure      ;
};

# after an unknown word * stays an operator (control)
test_statement 'foo *-1;', q{
	Token::Word       foo
	Token::Operator       *
	Token::Number         -1
	Token::Structure      ;
};

# §26, the colon: $: names a scalar, so *: is a glob, while *::foo stays the
# glob main::foo.
# *: is one glob
test_statement '*X = *:;', q{
	Token::Symbol     *X
	Token::Operator       =
	Token::Symbol         *:
	Token::Structure      ;
};

# *::foo stays one glob (control)
test_statement '*X = *::foo;', q{
	Token::Symbol     *X
	Token::Operator       =
	Token::Symbol         *::foo
	Token::Structure      ;
};

# §32, the siblings: $, and $= take the same wrong branch as $) once the
# signatures feature is on (perl: $, is the output field separator, $= the
# page length).  A nameless parameter is a $ followed by ) , or = INSIDE a
# signature, and only there.
# Magic=$, under the signatures feature is one Magic
test_document q{
	use v5.36;
	my $s = $,;
}, q{
	Statement::Include
	    Token::Word                 use
	    Token::Number::Version          v5.36
	    Token::Structure                ;
	Statement::Variable
	    Token::Word                 my
	    Token::Symbol                   $s
	    Token::Operator                 =
	    Token::Magic                    $,
	    Token::Structure                ;
};

# Magic=$= under the signatures feature is one Magic
test_document q{
	use v5.36;
	print $=;
}, q{
	Statement::Include
	    Token::Word                 use
	    Token::Number::Version          v5.36
	    Token::Structure                ;
	Statement
	    Token::Word                 print
	    Token::Magic                    $=
	    Token::Structure                ;
};

# The controls: nameless parameters in a named sub's, an anonymous sub's and
# an attributed sub's signature stay a $ Symbol.
# a nameless parameter stays a $ Symbol (control)
test_document q{
	use v5.36;
	sub f ($, $y) { 1 }
}, q{
	Statement::Include
	    Token::Word                    use
	    Token::Number::Version             v5.36
	    Token::Structure                   ;
	Statement::Sub
	    Token::Word                    sub
	    Token::Word                        f
	    Structure::Signature
	        Token::Structure               (
	        Statement::Expression
	            Token::Symbol                  $
	            Token::Operator                ,
	            Token::Symbol                  $y
	        Token::Structure               )
	    Structure::Block
	        Token::Structure               {
	        Statement
	            Token::Number                  1
	        Token::Structure               }
};

# a nameless parameter stays a $ Symbol (control)
test_document q{
	use v5.36;
	my $c = sub ($) { 1 };
}, q{
	Statement::Include
	    Token::Word                    use
	    Token::Number::Version             v5.36
	    Token::Structure                   ;
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $c
	    Token::Operator                    =
	    Token::Word                        sub
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Symbol                  $
	        Token::Structure               )
	    Structure::Block
	        Token::Structure               {
	        Statement
	            Token::Number                  1
	        Token::Structure               }
	    Token::Structure                   ;
};

# a nameless parameter stays a $ Symbol (control)
test_document q{
	use v5.36;
	sub g :prototype($) ($x, $=) { 1 }
}, q{
	Statement::Include
	    Token::Word                    use
	    Token::Number::Version             v5.36
	    Token::Structure                   ;
	Statement::Sub
	    Token::Word                    sub
	    Token::Word                        g
	    Token::Operator                    :
	    Token::Attribute                   prototype($)
	    Structure::Signature
	        Token::Structure               (
	        Statement::Expression
	            Token::Symbol                  $x
	            Token::Operator                ,
	            Token::Symbol                  $
	            Token::Operator                =
	        Token::Structure               )
	    Structure::Block
	        Token::Structure               {
	        Statement
	            Token::Number                  1
	        Token::Structure               }
};

# §7 and §8, more shapes.  perl reads a word before a colon as a LABEL only
# where it expects a statement (toke.c's XSTATE), and the colon after a
# declared variable or list introduces the declaration's attributes.
# an anonymous sub in a list takes an attribute, not a label
test_statement 'my @a = (sub :lvalue { 1 });', q{
	Statement::Variable
	    Token::Word                        my
	    Token::Symbol                          @a
	    Token::Operator                        =
	    Structure::List
	        Token::Structure                   (
	        Statement
	            Token::Word                        sub
	            Token::Operator                    :
	            Token::Attribute                   lvalue
	            Structure::Block
	                Token::Structure                   {
	                Statement
	                    Token::Number                      1
	                Token::Structure                   }
	        Token::Structure                   )
	    Token::Structure                       ;
};

# an anonymous sub in a list takes a spaced attribute
test_statement 'my @s = (sub : lvalue { 1 });', q{
	Statement::Variable
	    Token::Word                        my
	    Token::Symbol                          @s
	    Token::Operator                        =
	    Structure::List
	        Token::Structure                   (
	        Statement
	            Token::Word                        sub
	            Token::Operator                    :
	            Token::Attribute                   lvalue
	            Structure::Block
	                Token::Structure                   {
	                Statement
	                    Token::Number                      1
	                Token::Structure                   }
	        Token::Structure                   )
	    Token::Structure                       ;
};

# a declared list takes an attribute (perl 5.28 removed `unique` and
# rejects it by name, as an attribute)
test_statement 'our ($p, $q) : unique;', q{
	Statement::Variable
	    Token::Word                    our
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Symbol                  $p
	            Token::Operator                ,
	            Token::Symbol                  $q
	        Token::Structure               )
	    Token::Operator                    :
	    Token::Attribute                   unique
	    Token::Structure                   ;
};

# a state variable takes an attribute
test_statement 'state $n :shared = 0;', q{
	Statement::Variable
	    Token::Word           state
	    Token::Symbol             $n
	    Token::Operator           :
	    Token::Attribute          shared
	    Token::Operator           =
	    Token::Number             0
	    Token::Structure          ;
};

# The controls: labels at the start of a statement, after a block and after
# another label, and the colon of a ternary.
# a label at the start of the document (control)
test_statement 'LINE: for (1) { 1 }', q{
	Statement::Compound
	    Token::Label               LINE:
	    Token::Word                    for
	    Structure::List
	        Token::Structure           (
	        Statement
	            Token::Number              1
	        Token::Structure           )
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
};

# a label after a block (control)
test_document '{ 1 } NEXT: 1;', q{
	Statement::Compound
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	Statement::Compound
	    Token::Label               NEXT:
	Statement
	    Token::Number              1
	    Token::Structure               ;
};

# a label after a label (control)
test_document 'A: B: 1;', q{
	Statement::Compound
	    Token::Label          A:
	Statement::Compound
	    Token::Label          B:
	Statement
	    Token::Number         1
	    Token::Structure          ;
};

# the colon of a ternary (control)
test_statement '$x = $c ? $a : $b;', q{
	Token::Symbol     $x
	Token::Operator       =
	Token::Symbol         $c
	Token::Operator       ?
	Token::Symbol         $a
	Token::Operator       :
	Token::Symbol         $b
	Token::Structure      ;
};

# a word in a ternary is no label (control)
test_statement 'my $y = $c ? foo : bar;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $y
	    Token::Operator           =
	    Token::Symbol             $c
	    Token::Operator           ?
	    Token::Word               foo
	    Token::Operator           :
	    Token::Word               bar
	    Token::Structure          ;
};

# §8, a TYPED declaration.  perl's `my CLASS $var : attr` (and `my CLASS
# ($a, $b) : attr`) has the class name between the declarator and the
# variable; the colon still introduces the declaration's attributes.
# a typed declaration takes an attribute
test_statement 'my A $x : plugh;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Word               A
	    Token::Symbol             $x
	    Token::Operator           :
	    Token::Attribute          plugh
	    Token::Structure          ;
};

# a typed declaration with a qualified class takes an attribute
test_statement 'my Foo::Bar @s :shared = ();', q{
	Statement::Variable
	    Token::Word               my
	    Token::Word                   Foo::Bar
	    Token::Symbol                 @s
	    Token::Operator               :
	    Token::Attribute              shared
	    Token::Operator               =
	    Structure::List
	        Token::Structure          (
	        Token::Structure          )
	    Token::Structure              ;
};

# a typed declared list takes an attribute (perl 5.28 removed `unique` and
# rejects it by name, as an attribute)
test_statement 'our Dog ($p, $q) : unique;', q{
	Statement::Variable
	    Token::Word                    our
	    Token::Word                        Dog
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Symbol                  $p
	            Token::Operator                ,
	            Token::Symbol                  $q
	        Token::Structure               )
	    Token::Operator                    :
	    Token::Attribute                   unique
	    Token::Structure                   ;
};

# The control: a word before a variable that is not after a declarator keeps
# the colon an operator (print $x in a ternary).
# a ternary after print $x keeps its colon (control)
test_statement 'my $y = $c ? print $x : 1;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $y
	    Token::Operator           =
	    Token::Symbol             $c
	    Token::Operator           ?
	    Token::Word               print
	    Token::Symbol             $x
	    Token::Operator           :
	    Token::Number             1
	    Token::Structure          ;
};

# §18, the rest of the shape: perl's try (5.34) takes catch, and from 5.36
# finally, as ONE self-terminating statement -- `try BLOCK catch (VAR) BLOCK
# finally BLOCK` -- and Syntax::Keyword::Try also allows `try BLOCK finally
# BLOCK`.  The finally block belongs to the Statement::Compound, and the
# statement after it is a statement of its own.
# try/catch/finally is one Statement::Compound, the next statement its own
test_document q{
	use feature 'try';
	try { a() } catch ($e) { b() } finally { c() }
	d();
}, q{
	Statement::Include
	    Token::Word                       use
	    Token::Word                           feature
	    Token::Quote::Single                  'try'
	    Token::Structure                      ;
	Statement::Compound
	    Token::Word                       try
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Word                       a
	            Structure::List
	                Token::Structure                  (
	                Token::Structure                  )
	        Token::Structure                  }
	    Token::Word                           catch
	    Structure::List
	        Token::Structure                  (
	        Statement::Expression
	            Token::Symbol                     $e
	        Token::Structure                  )
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Word                       b
	            Structure::List
	                Token::Structure                  (
	                Token::Structure                  )
	        Token::Structure                  }
	    Token::Word                           finally
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Word                       c
	            Structure::List
	                Token::Structure                  (
	                Token::Structure                  )
	        Token::Structure                  }
	Statement
	    Token::Word                       d
	    Structure::List
	        Token::Structure                  (
	        Token::Structure                  )
	    Token::Structure                      ;
};

# try/finally (Syntax::Keyword::Try) is one Statement::Compound
test_document q{
	use Syntax::Keyword::Try;
	try { a() } finally { c() }
	d();
}, q{
	Statement::Include
	    Token::Word                       use
	    Token::Word                           Syntax::Keyword::Try
	    Token::Structure                      ;
	Statement::Compound
	    Token::Word                       try
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Word                       a
	            Structure::List
	                Token::Structure                  (
	                Token::Structure                  )
	        Token::Structure                  }
	    Token::Word                           finally
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Word                       c
	            Structure::List
	                Token::Structure                  (
	                Token::Structure                  )
	        Token::Structure                  }
	Statement
	    Token::Word                       d
	    Structure::List
	        Token::Structure                  (
	        Token::Structure                  )
	    Token::Structure                      ;
};

# try/catch without finally ends at its block (control)
test_document q{
	use feature 'try';
	try { a() } catch ($e) { b() }
	d();
}, q{
	Statement::Include
	    Token::Word                       use
	    Token::Word                           feature
	    Token::Quote::Single                  'try'
	    Token::Structure                      ;
	Statement::Compound
	    Token::Word                       try
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Word                       a
	            Structure::List
	                Token::Structure                  (
	                Token::Structure                  )
	        Token::Structure                  }
	    Token::Word                           catch
	    Structure::List
	        Token::Structure                  (
	        Statement::Expression
	            Token::Symbol                     $e
	        Token::Structure                  )
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Word                       b
	            Structure::List
	                Token::Structure                  (
	                Token::Structure                  )
	        Token::Structure                  }
	Statement
	    Token::Word                       d
	    Structure::List
	        Token::Structure                  (
	        Token::Structure                  )
	    Token::Structure                      ;
};

# §37, the rest of the family: every list operator that takes a block
# filehandle or program (print, printf, say, exec, system; with or without
# CORE::) reads a { right after its ( the way it reads it without the
# parens -- perl -e 'use feature "say"; my $fh = \*STDOUT;
# say({$fh} "a"); CORE::say({$fh} "b")' prints a and b.  The block is the
# first element of ONE statement inside the list.
# say: {$fh} is a Block opening the one plain statement in say({$fh} "a");
test_statement 'say({$fh} "a");', q{
	Token::Word                    say
	Structure::List
	    Token::Structure               (
	    Statement
	        Structure::Block
	            Token::Structure               {
	            Statement
	                Token::Symbol                  $fh
	            Token::Structure               }
	        Token::Quote::Double           "a"
	    Token::Structure               )
	Token::Structure                   ;
};

# CORE::say: {$fh} is a Block opening the one plain statement in CORE::say({$fh} "a");
test_statement 'CORE::say({$fh} "a");', q{
	Token::Word                    CORE::say
	Structure::List
	    Token::Structure               (
	    Statement
	        Structure::Block
	            Token::Structure               {
	            Statement
	                Token::Symbol                  $fh
	            Token::Structure               }
	        Token::Quote::Double           "a"
	    Token::Structure               )
	Token::Structure                   ;
};

# print with map in the list: {$fh} is a Block opening the one plain statement in print( {$fh} map { $_ } @d );
test_statement 'print( {$fh} map { $_ } @d );', q{
	Token::Word                    print
	Structure::List
	    Token::Structure               (
	    Statement
	        Structure::Block
	            Token::Structure               {
	            Statement
	                Token::Symbol                  $fh
	            Token::Structure               }
	        Token::Word                    map
	        Structure::Block
	            Token::Structure               {
	            Statement
	                Token::Magic                   $_
	            Token::Structure               }
	        Token::Symbol                  @d
	    Token::Structure               )
	Token::Structure                   ;
};

# system: {$prog} is a Block opening the one plain statement in system({$prog} "a", "b");
test_statement 'system({$prog} "a", "b");', q{
	Token::Word                    system
	Structure::List
	    Token::Structure               (
	    Statement
	        Structure::Block
	            Token::Structure               {
	            Statement
	                Token::Symbol                  $prog
	            Token::Structure               }
	        Token::Quote::Double           "a"
	        Token::Operator                ,
	        Token::Quote::Double           "b"
	    Token::Structure               )
	Token::Structure                   ;
};

# exec: {$prog} is a Block opening the one plain statement in exec({$prog} "a", "b");
test_statement 'exec({$prog} "a", "b");', q{
	Token::Word                    exec
	Structure::List
	    Token::Structure               (
	    Statement
	        Structure::Block
	            Token::Structure               {
	            Statement
	                Token::Symbol                  $prog
	            Token::Structure               }
	        Token::Quote::Double           "a"
	        Token::Operator                ,
	        Token::Quote::Double           "b"
	    Token::Structure               )
	Token::Structure                   ;
};

# print({a => 1}) stays an anonymous hash (control)
test_statement 'print({a => 1});', q{
	Token::Word                        print
	Structure::List
	    Token::Structure                   (
	    Statement
	        Structure::Constructor
	            Token::Structure                   {
	            Statement::Expression
	                Token::Word                        a
	                Token::Operator                    =>
	                Token::Number                      1
	            Token::Structure                   }
	    Token::Structure                   )
	Token::Structure                       ;
};

# §6 §10 §29, the whole loop-variable slot of foreach (perly.y's FOR rules):
# `for [my|our|state] $x`, a dereference (`for $$f`, `for ${$r}`,
# `for ${*$f}`), a refaliasing variable (`for \my %h`, `for my \%h`,
# `for \$x`) and the n-at-a-time list of 5.36 (`for my ($q, $r)`) all read
# `( LIST ) BLOCK` next.  Each is ONE Statement::Compound of type foreach,
# and the statement after it is its own.
{
	test_document 'for $$f (5, 11) { 1 } f();', q{
		Statement::Compound
		    Token::Word                  for
		    Token::Cast                      $
		    Token::Symbol                    $f
		    Structure::List
		        Token::Structure             (
		        Statement
		            Token::Number                5
		            Token::Operator              ,
		            Token::Number                11
		        Token::Structure             )
		    Structure::Block
		        Token::Structure             {
		        Statement
		            Token::Number                1
		        Token::Structure             }
		Statement
		    Token::Word                  f
		    Structure::List
		        Token::Structure             (
		        Token::Structure             )
		    Token::Structure                 ;
	};
	is +( compound_types('for $$f (5, 11) { 1 } f();') )[0], 'foreach',
	  'for $$f (5, 11) { 1 } f();: the compound is a foreach';
	test_document 'for ${$r} (5, 11) { 1 } f();', q{
		Statement::Compound
		    Token::Word                  for
		    Token::Cast                      $
		    Structure::Block
		        Token::Structure             {
		        Statement
		            Token::Symbol                $r
		        Token::Structure             }
		    Structure::List
		        Token::Structure             (
		        Statement
		            Token::Number                5
		            Token::Operator              ,
		            Token::Number                11
		        Token::Structure             )
		    Structure::Block
		        Token::Structure             {
		        Statement
		            Token::Number                1
		        Token::Structure             }
		Statement
		    Token::Word                  f
		    Structure::List
		        Token::Structure             (
		        Token::Structure             )
		    Token::Structure                 ;
	};
	is +( compound_types('for ${$r} (5, 11) { 1 } f();') )[0], 'foreach',
	  'for ${$r} (5, 11) { 1 } f();: the compound is a foreach';
}
{
	test_document 'for ${*$f} (5, 11) { 1 } f();', q{
		Statement::Compound
		    Token::Word                  for
		    Token::Cast                      $
		    Structure::Block
		        Token::Structure             {
		        Statement
		            Token::Cast                  *
		            Token::Symbol                    $f
		        Token::Structure             }
		    Structure::List
		        Token::Structure             (
		        Statement
		            Token::Number                5
		            Token::Operator              ,
		            Token::Number                11
		        Token::Structure             )
		    Structure::Block
		        Token::Structure             {
		        Statement
		            Token::Number                1
		        Token::Structure             }
		Statement
		    Token::Word                  f
		    Structure::List
		        Token::Structure             (
		        Token::Structure             )
		    Token::Structure                 ;
	};
	is +( compound_types('for ${*$f} (5, 11) { 1 } f();') )[0], 'foreach',
	  'for ${*$f} (5, 11) { 1 } f();: the compound is a foreach';
}
{
	test_document 'for $$$r (5, 11) { 1 } f();', q{
		Statement::Compound
		    Token::Word                  for
		    Token::Cast                      $
		    Token::Cast                      $
		    Token::Symbol                    $r
		    Structure::List
		        Token::Structure             (
		        Statement
		            Token::Number                5
		            Token::Operator              ,
		            Token::Number                11
		        Token::Structure             )
		    Structure::Block
		        Token::Structure             {
		        Statement
		            Token::Number                1
		        Token::Structure             }
		Statement
		    Token::Word                  f
		    Structure::List
		        Token::Structure             (
		        Token::Structure             )
		    Token::Structure                 ;
	};
	is +( compound_types('for $$$r (5, 11) { 1 } f();') )[0], 'foreach',
	  'for $$$r (5, 11) { 1 } f();: the compound is a foreach';
}
test_document 'for my ($q, $r) (@l) { 1 } f();', q{
	Statement::Compound
	    Token::Word                  for
	    Token::Word                      my
	    Structure::List
	        Token::Structure             (
	        Statement
	            Token::Symbol                $q
	            Token::Operator              ,
	            Token::Symbol                $r
	        Token::Structure             )
	    Structure::List
	        Token::Structure             (
	        Statement
	            Token::Symbol                @l
	        Token::Structure             )
	    Structure::Block
	        Token::Structure             {
	        Statement
	            Token::Number                1
	        Token::Structure             }
	Statement
	    Token::Word                  f
	    Structure::List
	        Token::Structure             (
	        Token::Structure             )
	    Token::Structure                 ;
};
is +( compound_types('for my ($q, $r) (@l) { 1 } f();') )[0], 'foreach',
  'for my ($q, $r) (@l) { 1 } f();: the compound is a foreach';
{
	test_document 'for \my %h (@l) { 1 } f();', q{
		Statement::Compound
		    Token::Word                for
		    Token::Cast                    \
		    Token::Word                    my
		    Token::Symbol                  %h
		    Structure::List
		        Token::Structure           (
		        Statement
		            Token::Symbol              @l
		        Token::Structure           )
		    Structure::Block
		        Token::Structure           {
		        Statement
		            Token::Number              1
		        Token::Structure           }
		Statement
		    Token::Word                f
		    Structure::List
		        Token::Structure           (
		        Token::Structure           )
		    Token::Structure               ;
	};
	is +( compound_types('for \my %h (@l) { 1 } f();') )[0], 'foreach',
	  'for \my %h (@l) { 1 } f();: the compound is a foreach';
	test_document 'for my \%h (@l) { 1 } f();', q{
		Statement::Compound
		    Token::Word                for
		    Token::Word                    my
		    Token::Cast                    \
		    Token::Symbol                  %h
		    Structure::List
		        Token::Structure           (
		        Statement
		            Token::Symbol              @l
		        Token::Structure           )
		    Structure::Block
		        Token::Structure           {
		        Statement
		            Token::Number              1
		        Token::Structure           }
		Statement
		    Token::Word                f
		    Structure::List
		        Token::Structure           (
		        Token::Structure           )
		    Token::Structure               ;
	};
}
is +( compound_types('for my \%h (@l) { 1 } f();') )[0], 'foreach',
  'for my \%h (@l) { 1 } f();: the compound is a foreach';
{
	test_document 'for \my $x (@l) { 1 } f();', q{
		Statement::Compound
		    Token::Word                for
		    Token::Cast                    \
		    Token::Word                    my
		    Token::Symbol                  $x
		    Structure::List
		        Token::Structure           (
		        Statement
		            Token::Symbol              @l
		        Token::Structure           )
		    Structure::Block
		        Token::Structure           {
		        Statement
		            Token::Number              1
		        Token::Structure           }
		Statement
		    Token::Word                f
		    Structure::List
		        Token::Structure           (
		        Token::Structure           )
		    Token::Structure               ;
	};
	is +( compound_types('for \my $x (@l) { 1 } f();') )[0], 'foreach',
	  'for \my $x (@l) { 1 } f();: the compound is a foreach';
	test_document 'for \$x (@l) { 1 } f();', q{
		Statement::Compound
		    Token::Word                for
		    Token::Cast                    \
		    Token::Symbol                  $x
		    Structure::List
		        Token::Structure           (
		        Statement
		            Token::Symbol              @l
		        Token::Structure           )
		    Structure::Block
		        Token::Structure           {
		        Statement
		            Token::Number              1
		        Token::Structure           }
		Statement
		    Token::Word                f
		    Structure::List
		        Token::Structure           (
		        Token::Structure           )
		    Token::Structure               ;
	};
	is +( compound_types('for \$x (@l) { 1 } f();') )[0], 'foreach',
	  'for \$x (@l) { 1 } f();: the compound is a foreach';
	test_document 'L: for \our @a (@l) { 1 } f();', q{
		Statement::Compound
		    Token::Label               L:
		    Token::Word                    for
		    Token::Cast                    \
		    Token::Word                    our
		    Token::Symbol                  @a
		    Structure::List
		        Token::Structure           (
		        Statement
		            Token::Symbol              @l
		        Token::Structure           )
		    Structure::Block
		        Token::Structure           {
		        Statement
		            Token::Number              1
		        Token::Structure           }
		Statement
		    Token::Word                f
		    Structure::List
		        Token::Structure           (
		        Token::Structure           )
		    Token::Structure               ;
	};
	is +( compound_types('L: for \our @a (@l) { 1 } f();') )[0], 'foreach',
	  'L: for \our @a (@l) { 1 } f();: the compound is a foreach';
}

# one compound, then f(); (control)
test_document 'for my $x (@l) { 1 } f();', q{
	Statement::Compound
	    Token::Word                for
	    Token::Word                    my
	    Token::Symbol                  $x
	    Structure::List
	        Token::Structure           (
	        Statement
	            Token::Symbol              @l
	        Token::Structure           )
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	Statement
	    Token::Word                f
	    Structure::List
	        Token::Structure           (
	        Token::Structure           )
	    Token::Structure               ;
};
test_document 'for $x qw(a b) { 1 } f();', q{
	Statement::Compound
	    Token::Word                  for
	    Token::Symbol                    $x
	    Token::QuoteLike::Words          qw(a b)
	    Structure::Block
	        Token::Structure             {
	        Statement
	            Token::Number                1
	        Token::Structure             }
	Statement
	    Token::Word                  f
	    Structure::List
	        Token::Structure             (
	        Token::Structure             )
	    Token::Structure                 ;
};
test_document 'for (my $i = 0; $i < 3; $i++) { 1 } f();', q{
	Statement::Compound
	    Token::Word                   for
	    Structure::For
	        Token::Structure              (
	        Statement::Variable
	            Token::Word                   my
	            Token::Symbol                 $i
	            Token::Operator               =
	            Token::Number                 0
	            Token::Structure              ;
	        Statement
	            Token::Symbol                 $i
	            Token::Operator               <
	            Token::Number                 3
	            Token::Structure              ;
	        Statement
	            Token::Symbol                 $i
	            Token::Operator               ++
	        Token::Structure              )
	    Structure::Block
	        Token::Structure              {
	        Statement
	            Token::Number                 1
	        Token::Structure              }
	Statement
	    Token::Word                   f
	    Structure::List
	        Token::Structure              (
	        Token::Structure              )
	    Token::Structure                  ;
};
test_document 'for (@l) { 1 } f();', q{
	Statement::Compound
	    Token::Word                for
	    Structure::List
	        Token::Structure           (
	        Statement
	            Token::Symbol              @l
	        Token::Structure           )
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	Statement
	    Token::Word                f
	    Structure::List
	        Token::Structure           (
	        Token::Structure           )
	    Token::Structure               ;
};

sub compound_types {
	my $doc = PPI::Document->new( \$_[0] ) or return;
	return map { $_->type } @{ $doc->find('PPI::Statement::Compound') || [] };
}

# §17 §36, the rest of the family: a [ or { right after a term subscripts
# it -- perl reads a dereference block (${$r}[0], ${a}[1], @{$r}[0, 1],
# %{$r}{'a'}) and a key/value slice (%h{'a'}, %a[0, 1]) the way it reads
# $a[1] and @h{'a'}.  The brackets are a Structure::Subscript.
# the last [...  is a Structure::Subscript (§36)
test_statement 'my $v = ${a}[1];', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $v
	    Token::Operator                    =
	    Token::Cast                        $
	    Structure::Block
	        Token::Structure               {
	        Statement
	            Token::Word                    a
	        Token::Structure               }
	    Structure::Subscript
	        Token::Structure               [
	        Statement::Expression
	            Token::Number                  1
	        Token::Structure               ]
	    Token::Structure                   ;
};

# the last [...  is a Structure::Subscript (§17)
test_statement 'my $v = ${$r}[0];', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $v
	    Token::Operator                    =
	    Token::Cast                        $
	    Structure::Block
	        Token::Structure               {
	        Statement
	            Token::Symbol                  $r
	        Token::Structure               }
	    Structure::Subscript
	        Token::Structure               [
	        Statement::Expression
	            Token::Number                  0
	        Token::Structure               ]
	    Token::Structure                   ;
};

# the last [...  is a Structure::Subscript (§17)
test_statement 'my @v = @{$r}[0, 1];', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      @v
	    Token::Operator                    =
	    Token::Cast                        @
	    Structure::Block
	        Token::Structure               {
	        Statement
	            Token::Symbol                  $r
	        Token::Structure               }
	    Structure::Subscript
	        Token::Structure               [
	        Statement::Expression
	            Token::Number                  0
	            Token::Operator                ,
	            Token::Number                  1
	        Token::Structure               ]
	    Token::Structure                   ;
};

# the last [...  is a Structure::Subscript (§17)
test_statement 'my %v = %{$r}[0, 1];', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      %v
	    Token::Operator                    =
	    Token::Cast                        %
	    Structure::Block
	        Token::Structure               {
	        Statement
	            Token::Symbol                  $r
	        Token::Structure               }
	    Structure::Subscript
	        Token::Structure               [
	        Statement::Expression
	            Token::Number                  0
	            Token::Operator                ,
	            Token::Number                  1
	        Token::Structure               ]
	    Token::Structure                   ;
};

# the last {...  is a Structure::Subscript (§17)
test_statement 'my %v = %{$r}{"a", "b"};', q{
	Statement::Variable
	    Token::Word                       my
	    Token::Symbol                         %v
	    Token::Operator                       =
	    Token::Cast                           %
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Symbol                     $r
	        Token::Structure                  }
	    Structure::Subscript
	        Token::Structure                  {
	        Statement::Expression
	            Token::Quote::Double              "a"
	            Token::Operator                   ,
	            Token::Quote::Double              "b"
	        Token::Structure                  }
	    Token::Structure                      ;
};

# the last {...  is a Structure::Subscript (§17)
test_statement 'my %v = %h{"a", "b"};', q{
	Statement::Variable
	    Token::Word                       my
	    Token::Symbol                         %v
	    Token::Operator                       =
	    Token::Symbol                         %h
	    Structure::Subscript
	        Token::Structure                  {
	        Statement::Expression
	            Token::Quote::Double              "a"
	            Token::Operator                   ,
	            Token::Quote::Double              "b"
	        Token::Structure                  }
	    Token::Structure                      ;
};

# the last [...  is a Structure::Subscript (§17)
test_statement 'my %v = %a[0, 1];', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      %v
	    Token::Operator                    =
	    Token::Symbol                      %a
	    Structure::Subscript
	        Token::Structure               [
	        Statement::Expression
	            Token::Number                  0
	            Token::Operator                ,
	            Token::Number                  1
	        Token::Structure               ]
	    Token::Structure                   ;
};

# after a block filehandle a [ is an anonymous array (control)
test_statement 'print {$fh} [1];', q{
	Token::Word             print
	Structure::Block
	    Token::Structure        {
	    Statement
	        Token::Symbol           $fh
	    Token::Structure        }
	Structure::Constructor
	    Token::Structure        [
	    Statement
	        Token::Number           1
	    Token::Structure        ]
	Token::Structure            ;
};

# ${$r}{a} is a Subscript (control)
test_statement 'my $v = ${$r}{a};', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $v
	    Token::Operator                    =
	    Token::Cast                        $
	    Structure::Block
	        Token::Structure               {
	        Statement
	            Token::Symbol                  $r
	        Token::Structure               }
	    Structure::Subscript
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	        Token::Structure               }
	    Token::Structure                   ;
};

# @h{...} is a Subscript (control)
test_statement 'my @v = @h{"a", "b"};', q{
	Statement::Variable
	    Token::Word                       my
	    Token::Symbol                         @v
	    Token::Operator                       =
	    Token::Symbol                         @h
	    Structure::Subscript
	        Token::Structure                  {
	        Statement::Expression
	            Token::Quote::Double              "a"
	            Token::Operator                   ,
	            Token::Quote::Double              "b"
	        Token::Structure                  }
	    Token::Structure                      ;
};

# %$r{...} is a Subscript (control)
test_statement 'my %v = %$r{"a", "b"};', q{
	Statement::Variable
	    Token::Word                       my
	    Token::Symbol                         %v
	    Token::Operator                       =
	    Token::Cast                           %
	    Token::Symbol                         $r
	    Structure::Subscript
	        Token::Structure                  {
	        Statement::Expression
	            Token::Quote::Double              "a"
	            Token::Operator                   ,
	            Token::Quote::Double              "b"
	        Token::Structure                  }
	    Token::Structure                      ;
};

# §5 -- a { where a statement starts is a block unless what follows says
# anonymous hash.  perl's rule (toke.c, the curly look-ahead): a } right
# away, or a first term that is a string or a word followed by =>, or a
# string, a number or a word not starting with a lower-case letter
# followed by a comma -- perl -e 'sub f { { "a", "foo" } } print ref f()'
# prints HASH, and so do { 1, 2 } and { Foo, 1 }; { foo, 1 }, { $x, 1 }
# and { 1.5, 2 } are blocks.
# the statement-initial { is a Structure::Block (control)
test_document '{ foo, 1 };', q{
	Statement::Compound
	    Structure::Block
	        Token::Structure             {
	        Statement
	            Token::Word                  foo
	            Token::Operator                  ,
	            Token::Number                    1
	        Token::Structure             }
	Statement::Null
	    Token::Structure             ;
};

# the statement-initial { is a Structure::Block (control)
test_document '{ $x, 1 };', q{
	Statement::Compound
	    Structure::Block
	        Token::Structure             {
	        Statement
	            Token::Symbol                $x
	            Token::Operator                  ,
	            Token::Number                    1
	        Token::Structure             }
	Statement::Null
	    Token::Structure             ;
};

# the statement-initial { is a Structure::Block (control)
test_document '{ 1.5, 2 };', q{
	Statement::Compound
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Number::Float              1.5
	            Token::Operator                       ,
	            Token::Number                         2
	        Token::Structure                  }
	Statement::Null
	    Token::Structure                  ;
};

# the statement-initial { is a Structure::Block (control)
test_document "{ 'a' };", q{
	Statement::Compound
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Quote::Single              'a'
	        Token::Structure                  }
	Statement::Null
	    Token::Structure                  ;
};

# the statement-initial { is a Structure::Constructor (control)
test_statement "{ 'a' => 1 };", q{
	Structure::Constructor
	    Token::Structure              {
	    Statement
	        Token::Quote::Single          'a'
	        Token::Operator               =>
	        Token::Number                 1
	    Token::Structure              }
	Token::Structure                  ;
};

# the statement-initial { is a Structure::Constructor (PCL §5)
test_statement "{ 'a', 'foo' };", q{
	Structure::Constructor
	    Token::Structure              {
	    Statement
	        Token::Quote::Single          'a'
	        Token::Operator               ,
	        Token::Quote::Single          'foo'
	    Token::Structure              }
	Token::Structure                  ;
};

# the statement-initial { is a Structure::Constructor (PCL §5)
test_statement '{ "a", 1 };', q{
	Structure::Constructor
	    Token::Structure              {
	    Statement
	        Token::Quote::Double          "a"
	        Token::Operator               ,
	        Token::Number                 1
	    Token::Structure              }
	Token::Structure                  ;
};

# the statement-initial { is a Structure::Constructor (PCL §5)
test_statement '{ 1, 2 };', q{
	Structure::Constructor
	    Token::Structure         {
	    Statement
	        Token::Number            1
	        Token::Operator          ,
	        Token::Number            2
	    Token::Structure         }
	Token::Structure             ;
};

# the statement-initial { is a Structure::Constructor (PCL §5)
test_statement '{ Foo, 1 };', q{
	Structure::Constructor
	    Token::Structure         {
	    Statement
	        Token::Word              Foo
	        Token::Operator          ,
	        Token::Number            1
	    Token::Structure         }
	Token::Structure             ;
};

# the statement-initial { is a Structure::Constructor (PCL §5)
test_statement '{ q(a), 1 };', q{
	Structure::Constructor
	    Token::Structure               {
	    Statement
	        Token::Quote::Literal          q(a)
	        Token::Operator                ,
	        Token::Number                  1
	    Token::Structure               }
	Token::Structure                   ;
};

# §13, the whole of it: the tokens of a document do not depend on the
# caller's $/.  In slurp mode ($/ undefined, as code that has just read
# the source is likely to be) a trailing comment absorbs its newline and
# the newline after __DATA__ / __END__ becomes a Comment.
{
	{
		my $src    = "# c\nx; # d\n__DATA__\nfoo\n";
		my $tokens = sub {
			join '|',
			  map { ref($_) . '=' . $_->content }
			  PPI::Document->new( \$src )->tokens;
		};
		my $plain = $tokens->();
		is do { local $/; $tokens->() }, $plain,
		  'the tokens are the same when $/ is undef';
		is do { local $/ = "\r\n"; $tokens->() }, $plain,
		  'the tokens are the same when $/ is "\r\n"';
	}
}

# §39 -- whitespace may stand between a sigil and its name (toke.c
# scan_ident skips it): `my $ bits = 5; print $bits` prints 5.
# the sigil and its name are one Symbol
test_statement 'my $ bits = 5;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $ bits
	    Token::Operator           =
	    Token::Number             5
	    Token::Structure          ;
};

# the sigil and its name are one Symbol
test_statement '$ x = 1;', q{
	Token::Symbol     $ x
	Token::Operator       =
	Token::Number         1
	Token::Structure      ;
};

# §40 -- a format body is picture text up to the line holding a lone `.`
# (toke.c scan_formline), never code:
# `format STDOUT =\nhello world\n.\nwrite;` prints hello world.
# the picture line of a format is not code
test_document q{
	format STDOUT =
	hello world
	.
	write;
}, q{
	Statement
	    Token::Word           format
	    Token::Word               STDOUT
	    Token::Operator           =
	    Token::Format:            "hello world\n.\n"
	Statement
	    Token::Word           write
	    Token::Structure          ;
};

# a format, write and print are three statements
test_document q{
	format STDOUT =
	@<< @>>
	$a, $b
	.
	write;
	print "after\n";
}, q{
	Statement
	    Token::Word               format
	    Token::Word                   STDOUT
	    Token::Operator               =
	    Token::Format:                "\@<< \@>>\n\$a, \$b\n.\n"
	Statement
	    Token::Word               write
	    Token::Structure              ;
	Statement
	    Token::Word               print
	    Token::Quote::Double          "after\n"
	    Token::Structure              ;
};

# format = (STDOUT): the body is one token
test_document q{
	format =
	@<<
	$x
	.
	print 1;
}, q{
	Statement
	    Token::Word           format
	    Token::Operator           =
	    Token::Format:            "\@<<\n\$x\n.\n"
	Statement
	    Token::Word           print
	    Token::Number             1
	    Token::Structure          ;
};

# format 'one = in a block: the block and the my are two statements
test_document q{
	{
	    format 'one =
	ab
	.
	}
	my $y = 2;
}, q{
	Statement::Compound
	    Structure::Block
	        Token::Structure             {
	        Statement
	            Token::Word                  format
	            Token::Word                      'one
	            Token::Operator                  =
	            Token::Format:                   "ab\n.\n"
	        Token::Structure             }
	Statement::Variable
	    Token::Word                  my
	    Token::Symbol                    $y
	    Token::Operator                  =
	    Token::Number                    2
	    Token::Structure                 ;
};

# two formats in a row and a statement: three statements
test_document q{
	format A =
	x
	.
	format B =
	y
	.
	1;
}, q{
	Statement
	    Token::Word           format
	    Token::Word               A
	    Token::Operator           =
	    Token::Format:            "x\n.\n"
	Statement
	    Token::Word           format
	    Token::Word               B
	    Token::Operator           =
	    Token::Format:            "y\n.\n"
	Statement
	    Token::Number         1
	    Token::Structure          ;
};

# format is a word here (control)
test_statement 'my %h = (format => 1);', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      %h
	    Token::Operator                    =
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Word                    format
	            Token::Operator                =>
	            Token::Number                  1
	        Token::Structure               )
	    Token::Structure                   ;
};

# format is a word here (control)
test_statement '$h{format} = 2;', q{
	Token::Symbol              $h
	Structure::Subscript
	    Token::Structure           {
	    Statement::Expression
	        Token::Word                format
	    Token::Structure           }
	Token::Operator                =
	Token::Number                  2
	Token::Structure               ;
};

# format is a word here (control)
test_statement '$o->format(1);', q{
	Token::Symbol              $o
	Token::Operator                ->
	Token::Word                    format
	Structure::List
	    Token::Structure           (
	    Statement::Expression
	        Token::Number              1
	    Token::Structure           )
	Token::Structure               ;
};

# format is a word here (control)
test_statement 'sub format { 1 }', q{
	Statement::Sub
	    Token::Word                sub
	    Token::Word                    format
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
};

# ... and after the format's . a statement starts, as after a ; (perl's
# t/comp/form_scope.t: `*STDOUT = *STDOUT7{FORMAT};` right after a format).
# after a format: *STDOUT = *A{FORMAT}; -- a statement starts
test_document q{
	format A =
	x
	.
	*STDOUT = *A{FORMAT};
}, q{
	Statement
	    Token::Word                    format
	    Token::Word                        A
	    Token::Operator                    =
	    Token::Format:                     "x\n.\n"
	Statement
	    Token::Symbol                  *STDOUT
	    Token::Operator                    =
	    Token::Symbol                      *A
	    Structure::Subscript
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    FORMAT
	        Token::Structure               }
	    Token::Structure                   ;
};

# after a format: *{"x"} = 1; -- a statement starts
test_document q{
	format A =
	x
	.
	*{"x"} = 1;
}, q{
	Statement
	    Token::Word                       format
	    Token::Word                           A
	    Token::Operator                       =
	    Token::Format:                        "x\n.\n"
	Statement
	    Token::Cast                       *
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Quote::Double              "x"
	        Token::Structure                  }
	    Token::Operator                       =
	    Token::Number                         1
	    Token::Structure                      ;
};

# after a format: /x/ and print; -- a statement starts
test_document q{
	format A =
	x
	.
	/x/ and print;
}, q{
	Statement
	    Token::Word               format
	    Token::Word                   A
	    Token::Operator               =
	    Token::Format:                "x\n.\n"
	Statement
	    Token::Regexp::Match      /x/
	    Token::Operator               and
	    Token::Word                   print
	    Token::Structure              ;
};

# ... and an argument line that opens a { runs to its matching } -- the block
# is code, where a lone . may close a NESTED format (perlform; perl's
# t/op/write.t 'nested formats').
# a nested format inside an argument block: the format and write are two statements
test_document q{
	format NEST =
	@<<<
	{
	    format BIRDS =
	@<<<<<
	$b;
	.
	    "nest"
	}
	.
	write NEST;
}, q{
	Statement
	    Token::Word           format
	    Token::Word               NEST
	    Token::Operator           =
	    Token::Format:            "\@<<<\n{\n    format BIRDS =\n\@<<<<<\n\$b;\n.\n    \"nest\"\n}\n.\n"
	Statement
	    Token::Word           write
	    Token::Word               NEST
	    Token::Structure          ;
};

# a { opening a PICTURE line is text (control)
test_document q[
	format P =
	{ literal
	.
	print 1;
], q[
	Statement
	    Token::Word           format
	    Token::Word               P
	    Token::Operator           =
	    Token::Format:            "{ literal\n.\n"
	Statement
	    Token::Word           print
	    Token::Number             1
	    Token::Structure          ;
];

# ... and a named sub declared right after a format takes its prototype and
# its attributes as anywhere else (perl's t/op/write.t: `sub has_format ($)`
# after three formats).
# after a format: sub hf ($) { 1 } -- Prototype=($)
test_document q{
	format A =
	x
	.
	sub hf ($) { 1 }
}, q{
	Statement
	    Token::Word                format
	    Token::Word                    A
	    Token::Operator                =
	    Token::Format:                 "x\n.\n"
	Statement::Sub
	    Token::Word                sub
	    Token::Word                    hf
	    Token::Prototype               ($)
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
};

# after a format: sub hf :lvalue { $v } -- Attribute=lvalue
test_document q{
	format A =
	x
	.
	sub hf :lvalue { $v }
}, q{
	Statement
	    Token::Word                format
	    Token::Word                    A
	    Token::Operator                =
	    Token::Format:                 "x\n.\n"
	Statement::Sub
	    Token::Word                sub
	    Token::Word                    hf
	    Token::Operator                :
	    Token::Attribute               lvalue
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Symbol              $v
	        Token::Structure           }
};

# §41 -- an empty package segment is part of the name (toke.c scan_word6,
# called scan_word from perl 5.42 on):
# `sub foo::::bar { 7 } print foo::::bar()` prints 7.
# foo::::bar is one Word
test_statement 'sub foo::::bar { 7 }', q{
	Statement::Sub
	    Token::Word                sub
	    Token::Word                    foo::::bar
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              7
	        Token::Structure           }
};

# foo::::bar is one Word
test_statement 'foo::::bar();', q{
	Token::Word           foo::::bar
	Structure::List
	    Token::Structure      (
	    Token::Structure      )
	Token::Structure          ;
};

# §42 -- a here-doc introduced inside a quote-like body takes its body
# from the lines after the statement, as anywhere else:
# `$_ = "a"; s/a/<<END/e;\nfoo\nEND\nprint;` prints foo.
{
	test_document q{
		$_ = 'a'; s/a/<<END/e;
		foo
		END
		print;
	}, q{
		Statement
		    Token::Magic                   $_
		    Token::Operator                    =
		    Token::Quote::Single               'a'
		    Token::Structure                   ;
		Statement
		    Token::Regexp::Substitute      s/a/<<END/e
		    Token::Structure                   ;
		Statement
		    Token::Word                    print
		    Token::Structure                   ;
	};

	# a regex code block introduces a here-doc too (t/base/lex.t)
	test_document q{
		print 1 unless qr/(?{<<END})/ eq 'x';
		foo
		END
		print 2;
	}, q{
		Statement
		    Token::Word                   print
		    Token::Number                     1
		    Token::Word                       unless
		    Token::QuoteLike::Regexp          qr/(?{<<END})/
		    Token::Operator                   eq
		    Token::Quote::Single              'x'
		    Token::Structure                  ;
		Statement
		    Token::Word                   print
		    Token::Number                     2
		    Token::Structure                  ;
	};

	# two markers in the replacement and a here-doc after it: the bodies
	# follow in the order of their markers
	is first_heredoc_body(
		"s/a/<<A . <<B/e; print <<C;\na\nA\nb\nB\nc\nC\nprint 4;\n"), "c\n",
	  's/a/<<A . <<B/e; print <<C: C reads its own body';
}

sub first_heredoc_body {
	my $doc = PPI::Document->new( \$_[0] ) or return '';
	my ($heredoc) = @{ $doc->find('PPI::Token::HereDoc') || [] };
	return $heredoc ? join( '', $heredoc->heredoc ) : '';
}

# the bodies a quote-like takes are written back by serialize, and counted
# by the locations
test_document q{
	s/a/<<A . <<B/e; print <<C;
	a
	A
	b
	B
	c
	C
	print 4;
}, q{
	Statement
	    Token::Regexp::Substitute      s/a/<<A . <<B/e
	    Token::Structure                   ;
	Statement
	    Token::Word                    print
	    Token::HereDoc                     <<C
	    Token::Structure                   ;
	Statement
	    Token::Word                    print
	    Token::Number                      4
	    Token::Structure                   ;
};
is last_significant_line(
	"s/a/<<A . <<B/e; print <<C;\na\nA\nb\nB\nc\nC\nprint 4;\n"), 8,
  'the statement after the bodies is on line 8';

sub last_significant_line {
	my $doc = PPI::Document->new( \$_[0] ) or return 0;
	$doc->index_locations;
	return ( grep { $_->significant } $doc->tokens )[-1]->location->[0];
}

# a marker on an earlier line of the token has its body inside the token,
# and 1 << 2 is a shift
# a here-doc body inside the replacement, or a shift: round-trips (control)
test_document q{
	s/a/<<END
	foo
	END
	/e; print 6;
}, q{
	Statement
	    Token::Regexp::Substitute:      "s/a/<<END\nfoo\nEND\n/e"
	    Token::Structure                    ;
	Statement
	    Token::Word                     print
	    Token::Number                       6
	    Token::Structure                    ;
};

# a here-doc body inside the replacement, or a shift: round-trips (control)
test_document q{
	s/a/1 << 2/e; print 7;
}, q{
	Statement
	    Token::Regexp::Substitute      s/a/1 << 2/e
	    Token::Structure                   ;
	Statement
	    Token::Word                    print
	    Token::Number                      7
	    Token::Structure                   ;
};

# §43 -- a lexical sub may be named like a keyword, and its name is then
# a sub call: `my sub s { "S@_" } print s(1)` prints S1.
# my sub s ... s(1): a call, not a substitution
test_document 'my sub s { "S@_" } print s(1), "\n";', q{
	Statement::Sub
	    Token::Word                       my
	    Token::Word                           sub
	    Token::Word                           s
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Quote::Double              "S@_"
	        Token::Structure                  }
	Statement
	    Token::Word                       print
	    Token::Word                           s
	    Structure::List
	        Token::Structure                  (
	        Statement::Expression
	            Token::Number                     1
	        Token::Structure                  )
	    Token::Operator                       ,
	    Token::Quote::Double                  "\n"
	    Token::Structure                      ;
};

# §44 -- CORE::__END__ and CORE::__DATA__ end the code like __END__ and
# __DATA__: `print "x\n";\nCORE::__END__\nnot code` prints x.
test_document q{
	print 1;
	CORE::__END__
	not code
}, q{
	Statement
	    Token::Word           print
	    Token::Number             1
	    Token::Structure          ;
	Statement::End
	    Token::Separator      CORE::__END__
};
test_document q{
	print 1;
	CORE::__DATA__
	not code
}, q{
	Statement
	    Token::Word           print
	    Token::Number             1
	    Token::Structure          ;
	Statement::Data
	    Token::Separator      CORE::__DATA__
	    Token::Data:              "not code\n"
};

# §45 -- `&` where a term is expected is the code sigil even before a
# space and a block (toke.c yyl_ampersand): `& {sub { print "ok\n" }};`
# prints ok.
# & {BLOCK} at a statement start: & is a Cast
test_statement '& {sub { print "ok\n" }};', q{
	Token::Cast                           &
	Structure::Block
	    Token::Structure                      {
	    Statement
	        Token::Word                           sub
	        Structure::Block
	            Token::Structure                      {
	            Statement
	                Token::Word                           print
	                Token::Quote::Double                      "ok\n"
	            Token::Structure                      }
	    Token::Structure                      }
	Token::Structure                          ;
};

# §46 -- the old package separator ' may open a sub name:
# `sub 'Hello'_he_said { "hi" } print Hello::_he_said()` prints hi.
# sub 'Hello'_he_said: the name is one Word
test_statement "sub 'Hello'_he_said { \"hi\" }", q{
	Statement::Sub
	    Token::Word                       sub
	    Token::Word                           'Hello'_he_said
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Quote::Double              "hi"
	        Token::Structure                  }
};

# §47 -- `WORD :` inside a ternary's middle operand is a word and the
# colon, never a label (a label only where a statement starts):
# `my $c = 0 ? ref shift : shift` is the second shift.
# 0 ? ref shift : shift: no label in a ternary
test_statement 'sub f { my $c = 0 ? ref shift : shift; $c }', q{
	Statement::Sub
	    Token::Word                   sub
	    Token::Word                       f
	    Structure::Block
	        Token::Structure              {
	        Statement::Variable
	            Token::Word                   my
	            Token::Symbol                     $c
	            Token::Operator                   =
	            Token::Number                     0
	            Token::Operator                   ?
	            Token::Word                       ref
	            Token::Word                       shift
	            Token::Operator                   :
	            Token::Word                       shift
	            Token::Structure                  ;
	        Statement
	            Token::Symbol                 $c
	        Token::Structure              }
};

# §13, the root: a PPI::Tokenizer used on its own (no PPI::Document, no
# Lexer) reads the same tokens whatever the caller's $/ is.  The comment and
# __END__ arms took their line end with chomp, which removes $/.
{
	{
		my $src    = "# c\nx; # d\n__END__ e\nfoo\n";
		my $tokens = sub {
			join '|',
			  map { ref($_) . '=' . $_->content }
			  @{ PPI::Tokenizer->new( \$src )->all_tokens };
		};
		my $plain = $tokens->();
		is do { local $/; $tokens->() }, $plain,
		  'a standalone tokenizer: the tokens are the same when $/ is undef';
	}
}

# §14, the after-a-block half: after the } of a block that opens a
# statement or that map, grep or sort takes perl expects a term, so <...> is
# a readline or a glob whatever it holds.  perl: my %h; my @l = map {
# $h{$_}++ } <DATA> reads DATA.  After a subscript's } or a do block's }
# (the controls) the < compares.
# a glob after a map block
test_statement 'my @l = map { $h{$_}++ } <op/*>;', q{
	Statement::Variable
	    Token::Word                            my
	    Token::Symbol                              @l
	    Token::Operator                            =
	    Token::Word                                map
	    Structure::Block
	        Token::Structure                       {
	        Statement
	            Token::Symbol                          $h
	            Structure::Subscript
	                Token::Structure                       {
	                Statement::Expression
	                    Token::Magic                           $_
	                Token::Structure                       }
	            Token::Operator                            ++
	        Token::Structure                       }
	    Token::QuoteLike::Readline                 <op/*>
	    Token::Structure                           ;
};

# a readline after a grep block
test_statement 'my @m = grep { 1 } <$fh>;', q{
	Statement::Variable
	    Token::Word                     my
	    Token::Symbol                       @m
	    Token::Operator                     =
	    Token::Word                         grep
	    Structure::Block
	        Token::Structure                {
	        Statement
	            Token::Number                   1
	        Token::Structure                }
	    Token::QuoteLike::Readline          <$fh>
	    Token::Structure                    ;
};

# a readline after a statement block (PPI already read <WORD> after any })
test_document 'if ($x) { } <STDIN>;', q{
	Statement::Compound
	    Token::Word                     if
	    Structure::Condition
	        Token::Structure                (
	        Statement::Expression
	            Token::Symbol                   $x
	        Token::Structure                )
	    Structure::Block
	        Token::Structure                {
	        Token::Structure                }
	Statement
	    Token::QuoteLike::Readline      <STDIN>
	    Token::Structure                    ;
};

# less-than after a subscript (control)
test_statement '$x = $h{a} < $b;', q{
	Token::Symbol              $x
	Token::Operator                =
	Token::Symbol                  $h
	Structure::Subscript
	    Token::Structure           {
	    Statement::Expression
	        Token::Word                a
	    Token::Structure           }
	Token::Operator                <
	Token::Symbol                  $b
	Token::Structure               ;
};

# less-than after a do block (control)
test_statement '$w = do { 1 } < 2;', q{
	Token::Symbol          $w
	Token::Operator            =
	Token::Word                do
	Structure::Block
	    Token::Structure       {
	    Statement
	        Token::Number          1
	    Token::Structure       }
	Token::Operator            <
	Token::Number              2
	Token::Structure           ;
};

# §20, the rest of the feature set: perl 5.36's `defer` and 5.38's
# `class` are enabled the same two ways (use feature, use experimental),
# and a lexer that changes how `defer {` and `class NAME` lex has to know
# they are on.  perl: use feature 'defer'; defer { print "b\n" } print "a\n"
# prints a then b.  Neither is in a version bundle.
{
	is feature_mods(q{use feature 'defer';})->{defer}, 'perl',
	  q{use feature 'defer'; enables defer};
	is feature_mods(q{use experimental 'defer';})->{defer}, 'perl',
	  q{use experimental 'defer'; enables defer};
	is feature_mods(q{use feature 'class';})->{class}, 'perl',
	  q{use feature 'class'; enables class};
	is feature_mods(q{use experimental 'class';})->{class}, 'perl',
	  q{use experimental 'class'; enables class};
}

sub feature_mods {
	my $doc = PPI::Document->new( \$_[0] ) or return {};
	my ($include) = @{ $doc->find('PPI::Statement::Include') || [] };
	return $include && $include->feature_mods || {};
}

# §48-§54, §57 -- the Lexer's structure rows found by PCL's expect-state
# checker.  A bracket's class is perl's lexer state at the bracket (toke.c
# yylex): after a term (XOPERATOR) a [ or { subscripts it; where a term is
# expected (XTERM) a { is an anonymous hash; a block that perl's grammar
# continues (continue) or ends (defer, class) decides the next statement.

# §48 -- a LIST SLICE: after the ) of a list or a qw() the lexer expects an
# operator (toke.c yyl_rightparen TERM), so the [ subscripts the list:
# `print +(10, 20)[1]` prints 20.
# the [ of the list slice is a Subscript
test_statement 'my @x = (1, 2, 3)[1];', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      @x
	    Token::Operator                    =
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Number                  1
	            Token::Operator                ,
	            Token::Number                  2
	            Token::Operator                ,
	            Token::Number                  3
	        Token::Structure               )
	    Structure::Subscript
	        Token::Structure               [
	        Statement::Expression
	            Token::Number                  1
	        Token::Structure               ]
	    Token::Structure                   ;
};

# the [ of the list slice is a Subscript
test_statement 'print qw(a b c)[1];', q{
	Token::Word                print
	Token::QuoteLike::Words        qw(a b c)
	Structure::Subscript
	    Token::Structure           [
	    Statement::Expression
	        Token::Number              1
	    Token::Structure           ]
	Token::Structure               ;
};

# the [ of the list slice is a Subscript
test_statement 'my ($p) = (sort { $b <=> $a } @a)[0];', q{
	Statement::Variable
	    Token::Word                          my
	    Structure::List
	        Token::Structure                     (
	        Statement::Expression
	            Token::Symbol                        $p
	        Token::Structure                     )
	    Token::Operator                          =
	    Structure::List
	        Token::Structure                     (
	        Statement::Expression
	            Token::Word                          sort
	            Structure::Block
	                Token::Structure                     {
	                Statement
	                    Token::Symbol                        $b
	                    Token::Operator                          <=>
	                    Token::Symbol                            $a
	                Token::Structure                     }
	            Token::Symbol                        @a
	        Token::Structure                     )
	    Structure::Subscript
	        Token::Structure                     [
	        Statement::Expression
	            Token::Number                        0
	        Token::Structure                     ]
	    Token::Structure                         ;
};

# the [ of the list slice is a Subscript
test_statement 'print +(10, 20)[1];', q{
	Token::Word                print
	Token::Operator                +
	Structure::List
	    Token::Structure           (
	    Statement::Expression
	        Token::Number              10
	        Token::Operator            ,
	        Token::Number              20
	    Token::Structure           )
	Structure::Subscript
	    Token::Structure           [
	    Statement::Expression
	        Token::Number              1
	    Token::Structure           ]
	Token::Structure               ;
};

# the [ of the list slice is a Subscript
test_statement 'my $s = (stat $f)[7];', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $s
	    Token::Operator                    =
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Word                    stat
	            Token::Symbol                  $f
	        Token::Structure               )
	    Structure::Subscript
	        Token::Structure               [
	        Statement::Expression
	            Token::Number                  7
	        Token::Structure               ]
	    Token::Structure                   ;
};

# the [ of the list slice is a Subscript
test_statement 'my $l = (@a)[-1];', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $l
	    Token::Operator                    =
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Symbol                  @a
	        Token::Structure               )
	    Structure::Subscript
	        Token::Structure               [
	        Statement::Expression
	            Token::Number                  -1
	        Token::Structure               ]
	    Token::Structure                   ;
};

# the [ of the list slice is a Subscript
test_statement 'my @w = qw(a b c)[1, 2];', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      @w
	    Token::Operator                    =
	    Token::QuoteLike::Words            qw(a b c)
	    Structure::Subscript
	        Token::Structure               [
	        Statement::Expression
	            Token::Number                  1
	            Token::Operator                ,
	            Token::Number                  2
	        Token::Structure               ]
	    Token::Structure                   ;
};

# the [ of the list slice is a Subscript
test_statement '$h{ (1, 2)[0] } = 1;', q{
	Token::Symbol                      $h
	Structure::Subscript
	    Token::Structure                   {
	    Statement
	        Structure::List
	            Token::Structure                   (
	            Statement::Expression
	                Token::Number                      1
	                Token::Operator                    ,
	                Token::Number                      2
	            Token::Structure                   )
	        Structure::Subscript
	            Token::Structure                   [
	            Statement::Expression
	                Token::Number                      0
	            Token::Structure                   ]
	    Token::Structure                   }
	Token::Operator                        =
	Token::Number                          1
	Token::Structure                       ;
};

# the [ of the list slice is a Subscript
test_statement '(1, 2)[0] or die;', q{
	Structure::List
	    Token::Structure           (
	    Statement::Expression
	        Token::Number              1
	        Token::Operator            ,
	        Token::Number              2
	    Token::Structure           )
	Structure::Subscript
	    Token::Structure           [
	    Statement::Expression
	        Token::Number              0
	    Token::Structure           ]
	Token::Operator                or
	Token::Word                    die
	Token::Structure               ;
};

# the [ of the list slice is a Subscript
test_statement 'print "x" if (0, 1)[1];', q{
	Token::Word                print
	Token::Quote::Double           "x"
	Token::Word                    if
	Structure::Condition
	    Token::Structure           (
	    Statement::Expression
	        Token::Number              0
	        Token::Operator            ,
	        Token::Number              1
	    Token::Structure           )
	Structure::Subscript
	    Token::Structure           [
	    Statement::Expression
	        Token::Number              1
	    Token::Structure           ]
	Token::Structure               ;
};

# the [ of the list slice is a Subscript
test_statement 'my $e = $code->()[1];', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $e
	    Token::Operator                    =
	    Token::Symbol                      $code
	    Token::Operator                    ->
	    Structure::List
	        Token::Structure               (
	        Token::Structure               )
	    Structure::Subscript
	        Token::Structure               [
	        Statement::Expression
	            Token::Number                  1
	        Token::Structure               ]
	    Token::Structure                   ;
};

# the [ of the list slice is a Subscript
test_statement 'my $r = [ (1, 2)[0] ];', q{
	Statement::Variable
	    Token::Word                            my
	    Token::Symbol                              $r
	    Token::Operator                            =
	    Structure::Constructor
	        Token::Structure                       [
	        Statement
	            Structure::List
	                Token::Structure                       (
	                Statement::Expression
	                    Token::Number                          1
	                    Token::Operator                        ,
	                    Token::Number                          2
	                Token::Structure                       )
	            Structure::Subscript
	                Token::Structure                       [
	                Statement::Expression
	                    Token::Number                          0
	                Token::Structure                       ]
	        Token::Structure                       ]
	    Token::Structure                           ;
};

# the { after the slice subscripts it
test_statement 'my $v = (f())[0]{k};', q{
	Statement::Variable
	    Token::Word                       my
	    Token::Symbol                         $v
	    Token::Operator                       =
	    Structure::List
	        Token::Structure                  (
	        Statement::Expression
	            Token::Word                       f
	            Structure::List
	                Token::Structure                  (
	                Token::Structure                  )
	        Token::Structure                  )
	    Structure::Subscript
	        Token::Structure                  [
	        Statement::Expression
	            Token::Number                     0
	        Token::Structure                  ]
	    Structure::Subscript
	        Token::Structure                  {
	        Statement::Expression
	            Token::Word                       k
	        Token::Structure                  }
	    Token::Structure                      ;
};

# an anonymous array (control)
test_statement 'my $r = [1];', q{
	Statement::Variable
	    Token::Word                 my
	    Token::Symbol                   $r
	    Token::Operator                 =
	    Structure::Constructor
	        Token::Structure            [
	        Statement
	            Token::Number               1
	        Token::Structure            ]
	    Token::Structure                ;
};

# an anonymous array (control)
test_statement 'foo([1, 2]);', q{
	Token::Word                      foo
	Structure::List
	    Token::Structure                 (
	    Statement
	        Structure::Constructor
	            Token::Structure                 [
	            Statement
	                Token::Number                    1
	                Token::Operator                  ,
	                Token::Number                    2
	            Token::Structure                 ]
	    Token::Structure                 )
	Token::Structure                     ;
};

# an anonymous array (control)
test_statement 'print [1];', q{
	Token::Word             print
	Structure::Constructor
	    Token::Structure        [
	    Statement
	        Token::Number           1
	    Token::Structure        ]
	Token::Structure            ;
};

# an anonymous array (control)
test_statement 'return [1];', q{
	Statement::Break
	    Token::Word                 return
	    Structure::Constructor
	        Token::Structure            [
	        Statement
	            Token::Number               1
	        Token::Structure            ]
	    Token::Structure                ;
};

# §49 §57 -- a GLOB SLOT: *NAME is a complete term, so the { after it
# subscripts the glob (toke.c yyl_leftcurly under XOPERATOR):
# `*STDOUT{IO}`, `*x{HASH}`, `*main::f{CODE}`.
# the braces after the glob are Subscripts
test_statement 'print ref(*STDOUT{IO});', q{
	Token::Word                        print
	Token::Word                            ref
	Structure::List
	    Token::Structure                   (
	    Statement::Expression
	        Token::Symbol                      *STDOUT
	        Structure::Subscript
	            Token::Structure                   {
	            Statement::Expression
	                Token::Word                        IO
	            Token::Structure                   }
	    Token::Structure                   )
	Token::Structure                       ;
};

# the braces after the glob are Subscripts
test_statement 'my $h = *x{HASH};', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $h
	    Token::Operator                    =
	    Token::Symbol                      *x
	    Structure::Subscript
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    HASH
	        Token::Structure               }
	    Token::Structure                   ;
};

# the braces after the glob are Subscripts
test_statement 'my $c = *main::f{CODE};', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $c
	    Token::Operator                    =
	    Token::Symbol                      *main::f
	    Structure::Subscript
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    CODE
	        Token::Structure               }
	    Token::Structure                   ;
};

# the braces after the glob are Subscripts
test_statement 'my $v = *x{HASH}{a};', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $v
	    Token::Operator                    =
	    Token::Symbol                      *x
	    Structure::Subscript
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    HASH
	        Token::Structure               }
	    Structure::Subscript
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	        Token::Structure               }
	    Token::Structure                   ;
};

# *$g{SCALAR} is a Subscript (control)
test_statement 'my $s = *$g{SCALAR};', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $s
	    Token::Operator                    =
	    Token::Cast                        *
	    Token::Symbol                      $g
	    Structure::Subscript
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    SCALAR
	        Token::Structure               }
	    Token::Structure                   ;
};

# §50 -- where a term is expected a { is an anonymous hash: after die or
# exists (toke.c XTERM), and after map / grep when the first thing inside
# is a word or a string followed by a comma or => (the XREF look-ahead):
# `map {a => $_}, 1, 2` returns two hashes.
# the first { is an anonymous hash
test_statement 'die { code => 42 };', q{
	Token::Word                die
	Structure::Constructor
	    Token::Structure           {
	    Statement::Expression
	        Token::Word                code
	        Token::Operator            =>
	        Token::Number              42
	    Token::Structure           }
	Token::Structure               ;
};

# the first { is an anonymous hash
test_statement 'print exists { k => undef }->{k};', q{
	Token::Word                print
	Token::Word                    exists
	Structure::Constructor
	    Token::Structure           {
	    Statement::Expression
	        Token::Word                k
	        Token::Operator            =>
	        Token::Word                undef
	    Token::Structure           }
	Token::Operator                ->
	Structure::Subscript
	    Token::Structure           {
	    Statement::Expression
	        Token::Word                k
	    Token::Structure           }
	Token::Structure               ;
};

# the first { is an anonymous hash
test_statement 'my @r = map {a => $_}, 1, 2;', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      @r
	    Token::Operator                    =
	    Token::Word                        map
	    Structure::Constructor
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	            Token::Operator                =>
	            Token::Magic                   $_
	        Token::Structure               }
	    Token::Operator                    ,
	    Token::Number                      1
	    Token::Operator                    ,
	    Token::Number                      2
	    Token::Structure                   ;
};

# a map block (control)
test_statement 'my @t = map { $_ => 1 } @x;', q{
	Statement::Variable
	    Token::Word                  my
	    Token::Symbol                    @t
	    Token::Operator                  =
	    Token::Word                      map
	    Structure::Block
	        Token::Structure             {
	        Statement
	            Token::Magic                 $_
	            Token::Operator                  =>
	            Token::Number                    1
	        Token::Structure             }
	    Token::Symbol                    @x
	    Token::Structure                 ;
};

# a map block (control)
test_statement 'my @u = map { lc($_) => 1 } @x;', q{
	Statement::Variable
	    Token::Word                            my
	    Token::Symbol                              @u
	    Token::Operator                            =
	    Token::Word                                map
	    Structure::Block
	        Token::Structure                       {
	        Statement
	            Token::Word                            lc
	            Structure::List
	                Token::Structure                       (
	                Statement::Expression
	                    Token::Magic                           $_
	                Token::Structure                       )
	            Token::Operator                            =>
	            Token::Number                              1
	        Token::Structure                       }
	    Token::Symbol                              @x
	    Token::Structure                           ;
};

# §51 -- a bare block is a loop that runs once, so it takes a continue
# block (perly.y: block cont): `{ $n++ } continue { $n += 10 }` is one
# statement, and the statement after it is its own.
# a bare block with a continue block is one compound statement
test_document '{ $n++ } continue { $n += 10 } print "$n\n";', q{
	Statement::Compound
	    Structure::Block
	        Token::Structure             {
	        Statement
	            Token::Symbol                $n
	            Token::Operator                  ++
	        Token::Structure             }
	    Token::Word                      continue
	    Structure::Block
	        Token::Structure             {
	        Statement
	            Token::Symbol                $n
	            Token::Operator                  +=
	            Token::Number                    10
	        Token::Structure             }
	Statement
	    Token::Word                  print
	    Token::Quote::Double             "$n\n"
	    Token::Structure                 ;
};

# §52 -- under the defer feature (perl 5.36) `defer BLOCK` is a statement
# that ends at its block: the print after it is the next statement.
{
	test_document
	  "use feature 'defer'; { defer { print \"b\\n\" } print \"a\\n\"; }", q{
		Statement::Include
		    Token::Word                               use
		    Token::Word                                   feature
		    Token::Quote::Single                          'defer'
		    Token::Structure                              ;
		Statement::Compound
		    Structure::Block
		        Token::Structure                          {
		        Statement::Compound
		            Token::Word                               defer
		            Structure::Block
		                Token::Structure                          {
		                Statement
		                    Token::Word                               print
		                    Token::Quote::Double                          "b\n"
		                Token::Structure                          }
		        Statement
		            Token::Word                               print
		            Token::Quote::Double                          "a\n"
		            Token::Structure                              ;
		        Token::Structure                          }
	};
	is +(
		compound_types(
			q{use feature 'defer'; { defer { print "b\n" } print "a\n"; }})
	)[-1], 'defer', 'defer BLOCK is a compound statement of type defer';
}

# without the feature defer is an ordinary word (control)
test_statement 'defer { print "b\n" } print "a\n";', q{
	Token::Word                   defer
	Structure::Block
	    Token::Structure              {
	    Statement
	        Token::Word                   print
	        Token::Quote::Double              "b\n"
	    Token::Structure              }
	Token::Word                       print
	Token::Quote::Double              "a\n"
	Token::Structure                  ;
};

# §53 -- the class feature (perl 5.38): `class NAME BLOCK`, `method NAME
# BLOCK` and `ADJUST BLOCK` are statements that end at their block,
# `field` is a statement of its own, and the colon of `class NAME
# :isa(PARENT)` starts an attribute, not a label (PPI reads `:isa(PARENT)`
# as an operator, a word and a list).
# class NAME BLOCK ends at its block
test_document
"use feature 'class'; class P { field \$v = 1; method get { \$v } } print P->new->get;",
  q{
	Statement::Include
	    Token::Word                        use
	    Token::Word                            feature
	    Token::Quote::Single                   'class'
	    Token::Structure                       ;
	Statement::Package
	    Token::Word                        class
	    Token::Word                            P
	    Structure::Block
	        Token::Structure                   {
	        Statement::Variable
	            Token::Word                        field
	            Token::Symbol                          $v
	            Token::Operator                        =
	            Token::Number                          1
	            Token::Structure                       ;
	        Statement::Sub
	            Token::Word                        method
	            Token::Word                            get
	            Structure::Block
	                Token::Structure                   {
	                Statement
	                    Token::Symbol                      $v
	                Token::Structure                   }
	        Token::Structure                   }
	Statement
	    Token::Word                        print
	    Token::Word                            P
	    Token::Operator                        ->
	    Token::Word                            new
	    Token::Operator                        ->
	    Token::Word                            get
	    Token::Structure                       ;
};

# class / field / method / ADJUST build their statements
test_document
"use feature 'class'; class P 1.0 :isa(Q) { field \$v :param = 1; method get { \$v } ADJUST { \$v++ } } class R; field \@w;",
  q{
	Statement::Include
	    Token::Word                          use
	    Token::Word                              feature
	    Token::Quote::Single                     'class'
	    Token::Structure                         ;
	Statement::Package
	    Token::Word                          class
	    Token::Word                              P
	    Token::Number::Float                     1.0
	    Token::Operator                          :
	    Token::Word                              isa
	    Structure::List
	        Token::Structure                     (
	        Statement::Expression
	            Token::Word                          Q
	        Token::Structure                     )
	    Structure::Block
	        Token::Structure                     {
	        Statement::Variable
	            Token::Word                          field
	            Token::Symbol                            $v
	            Token::Operator                          :
	            Token::Word                              param
	            Token::Operator                          =
	            Token::Number                            1
	            Token::Structure                         ;
	        Statement::Sub
	            Token::Word                          method
	            Token::Word                              get
	            Structure::Block
	                Token::Structure                     {
	                Statement
	                    Token::Symbol                        $v
	                Token::Structure                     }
	        Statement::Scheduled
	            Token::Word                          ADJUST
	            Structure::Block
	                Token::Structure                     {
	                Statement
	                    Token::Symbol                        $v
	                    Token::Operator                          ++
	                Token::Structure                     }
	        Token::Structure                     }
	Statement::Package
	    Token::Word                          class
	    Token::Word                              R
	    Token::Structure                         ;
	Statement::Variable
	    Token::Word                          field
	    Token::Symbol                            @w
	    Token::Structure                         ;
};

# class NAME :isa(P): a class statement, and no label
test_document q{use feature 'class'; class Q :isa(P);}, q{
	Statement::Include
	    Token::Word                    use
	    Token::Word                        feature
	    Token::Quote::Single               'class'
	    Token::Structure                   ;
	Statement::Package
	    Token::Word                    class
	    Token::Word                        Q
	    Token::Operator                    :
	    Token::Word                        isa
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Word                    P
	        Token::Structure               )
	    Token::Structure                   ;
};

# without the feature class is an ordinary word (control)
test_statement 'class P { 1 } print 2;', q{
	Token::Word            class
	Token::Word                P
	Structure::Block
	    Token::Structure       {
	    Statement
	        Token::Number          1
	    Token::Structure       }
	Token::Word                print
	Token::Number              2
	Token::Structure           ;
};

# §54 -- `*{EXPR}` names a glob through a dereference block (toke.c
# yyl_star: the cast's block is a block), also as require's argument.
# require *{"..."}: the dereference block is a Block
test_statement 'require *{"\0a"};', q{
	Statement::Include
	    Token::Word                       require
	    Token::Cast                           *
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Quote::Double              "\0a"
	        Token::Structure                  }
	    Token::Structure                      ;
};

# §14, the list-operator half: after a builtin that takes an operand (sort,
# reverse, print, return) perl expects a term, so `<...>` is a readline or a
# glob whatever it holds (toke.c yyl_leftpointy), even a path with a -DIGIT
# in it: `my @b = sort </tmp/x-1/y/*.pl>; print 1;` globs and prints 1.
# Read as a less-than, the - became an operator, the 1 a Number and the y/
# a transliteration that swallowed the next statement.
# sort </tmp/x-1/y/*.pl>: the glob after sort is one readline
test_document 'my @b = sort </tmp/x-1/y/*.pl>; print 1;', q{
	Statement::Variable
	    Token::Word                     my
	    Token::Symbol                       @b
	    Token::Operator                     =
	    Token::Word                         sort
	    Token::QuoteLike::Readline          </tmp/x-1/y/*.pl>
	    Token::Structure                    ;
	Statement
	    Token::Word                     print
	    Token::Number                       1
	    Token::Structure                    ;
};

# §43, more spellings: a lexical sub named like a quote-like operator or
# like the x operator is called by its bare name in its scope (toke.c
# yyl_keylookup looks in the pad first) -- `my sub y { "Y@_" } my sub x
# { "X@_" } print y(2), x(5)` prints Y2X5 -- while after a term x is still
# the repetition operator and after the block's } the keyword is back:
# `{ my sub s { 1 } } s/a/b/` substitutes.
# my sub y / my sub x: y(2) and x(5) are calls, 3 x 2 repeats
test_document 'my sub y { 1 } my sub x { 2 } print y(2), x(5), 3 x 2;', q{
	Statement::Sub
	    Token::Word                    my
	    Token::Word                        sub
	    Token::Word                        y
	    Structure::Block
	        Token::Structure               {
	        Statement
	            Token::Number                  1
	        Token::Structure               }
	Statement::Sub
	    Token::Word                    my
	    Token::Word                        sub
	    Token::Word                        x
	    Structure::Block
	        Token::Structure               {
	        Statement
	            Token::Number                  2
	        Token::Structure               }
	Statement
	    Token::Word                    print
	    Token::Word                        y
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Number                  2
	        Token::Structure               )
	    Token::Operator                    ,
	    Token::Word                        x
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Number                  5
	        Token::Structure               )
	    Token::Operator                    ,
	    Token::Number                      3
	    Token::Operator                    x
	    Token::Number                      2
	    Token::Structure                   ;
};

# after the block of my sub s, s/a/b/ substitutes again
test_document '{ my sub s { 1 } s(1); } s/a/b/;', q{
	Statement::Compound
	    Structure::Block
	        Token::Structure                       {
	        Statement::Sub
	            Token::Word                            my
	            Token::Word                                sub
	            Token::Word                                s
	            Structure::Block
	                Token::Structure                       {
	                Statement
	                    Token::Number                          1
	                Token::Structure                       }
	        Statement
	            Token::Word                            s
	            Structure::List
	                Token::Structure                       (
	                Statement::Expression
	                    Token::Number                          1
	                Token::Structure                       )
	            Token::Structure                           ;
	        Token::Structure                       }
	Statement
	    Token::Regexp::Substitute              s/a/b/
	    Token::Structure                           ;
};

# §58 -- a METHOD named like a condition keyword: a word after -> is a
# method name (toke.c reads it where it expects an operator), so the ( after
# it holds the method's arguments, as after any other method name:
# `sub F::if { "if$_[1]" } print F->if(1)` prints if1.
for my $kw (qw( if elsif unless while until )) {
	test_statement "\$f->$kw(1);", qq{
		Token::Symbol              \$f
		Token::Operator                ->
		Token::Word                    $kw
		Structure::List
		    Token::Structure           (
		    Statement::Expression
		        Token::Number              1
		    Token::Structure           )
		Token::Structure               ;
	};
}

# if (...) / elsif (...): conditions (control)
test_statement 'if ($x) { 1 } elsif ($y) { 2 }', q{
	Statement::Compound
	    Token::Word                    if
	    Structure::Condition
	        Token::Structure               (
	        Statement::Expression
	            Token::Symbol                  $x
	        Token::Structure               )
	    Structure::Block
	        Token::Structure               {
	        Statement
	            Token::Number                  1
	        Token::Structure               }
	    Token::Word                        elsif
	    Structure::Condition
	        Token::Structure               (
	        Statement::Expression
	            Token::Symbol                  $y
	        Token::Structure               )
	    Structure::Block
	        Token::Structure               {
	        Statement
	            Token::Number                  2
	        Token::Structure               }
};

# §59 -- perl lexes the block of map, grep and sort, a print-family
# filehandle block and the block of a $ @ % & dereference where it expects
# a reference, and a { right after that block's { is an anonymous hash
# whatever follows it (toke.c yyl_leftcurly, block_expectation: "treat it
# as a term to make ${{...}}{k} ... dwim"):
# `my @c = map { { %$_, x => 1 } } ({a => 1}); print scalar(@c)` prints 1.
# the inner { is an anonymous hash
test_statement 'my @c = map { { %$_, x => 1 } } @l;', q{
	Statement::Variable
	    Token::Word                          my
	    Token::Symbol                            @c
	    Token::Operator                          =
	    Token::Word                              map
	    Structure::Block
	        Token::Structure                     {
	        Statement
	            Structure::Constructor
	                Token::Structure                     {
	                Statement
	                    Token::Cast                          %
	                    Token::Magic                         $_
	                    Token::Operator                      ,
	                    Token::Word                          x
	                    Token::Operator                      =>
	                    Token::Number                        1
	                Token::Structure                     }
	        Token::Structure                     }
	    Token::Symbol                            @l
	    Token::Structure                         ;
};

# the inner { is an anonymous hash
test_statement 'my @c = map { { $_, 1 } } @l;', q{
	Statement::Variable
	    Token::Word                          my
	    Token::Symbol                            @c
	    Token::Operator                          =
	    Token::Word                              map
	    Structure::Block
	        Token::Structure                     {
	        Statement
	            Structure::Constructor
	                Token::Structure                     {
	                Statement
	                    Token::Magic                         $_
	                    Token::Operator                      ,
	                    Token::Number                        1
	                Token::Structure                     }
	        Token::Structure                     }
	    Token::Symbol                            @l
	    Token::Structure                         ;
};

# the inner { is an anonymous hash
test_statement 'my @g = grep { { $_, 1 } } @l;', q{
	Statement::Variable
	    Token::Word                          my
	    Token::Symbol                            @g
	    Token::Operator                          =
	    Token::Word                              grep
	    Structure::Block
	        Token::Structure                     {
	        Statement
	            Structure::Constructor
	                Token::Structure                     {
	                Statement
	                    Token::Magic                         $_
	                    Token::Operator                      ,
	                    Token::Number                        1
	                Token::Structure                     }
	        Token::Structure                     }
	    Token::Symbol                            @l
	    Token::Structure                         ;
};

# the inner { is an anonymous hash
test_statement 'my @c = map({ { %$_ } } @l);', q{
	Statement::Variable
	    Token::Word                                 my
	    Token::Symbol                                   @c
	    Token::Operator                                 =
	    Token::Word                                     map
	    Structure::List
	        Token::Structure                            (
	        Statement
	            Structure::Block
	                Token::Structure                            {
	                Statement
	                    Structure::Constructor
	                        Token::Structure                            {
	                        Statement
	                            Token::Cast                                 %
	                            Token::Magic                                $_
	                        Token::Structure                            }
	                Token::Structure                            }
	            Token::Symbol                               @l
	        Token::Structure                            )
	    Token::Structure                                ;
};

# the inner { is an anonymous hash
test_statement 'my $v = ${ { $k, 1 } }{a};', q{
	Statement::Variable
	    Token::Word                          my
	    Token::Symbol                            $v
	    Token::Operator                          =
	    Token::Cast                              $
	    Structure::Block
	        Token::Structure                     {
	        Statement
	            Structure::Constructor
	                Token::Structure                     {
	                Statement
	                    Token::Symbol                        $k
	                    Token::Operator                      ,
	                    Token::Number                        1
	                Token::Structure                     }
	        Token::Structure                     }
	    Structure::Subscript
	        Token::Structure                     {
	        Statement::Expression
	            Token::Word                          a
	        Token::Structure                     }
	    Token::Structure                         ;
};

# a block where perl starts a statement (control)
test_statement 'my @c = map {; { $_, 1 } } @l;', q{
	Statement::Variable
	    Token::Word                          my
	    Token::Symbol                            @c
	    Token::Operator                          =
	    Token::Word                              map
	    Structure::Block
	        Token::Structure                     {
	        Statement::Null
	            Token::Structure                     ;
	        Statement::Compound
	            Structure::Block
	                Token::Structure                     {
	                Statement
	                    Token::Magic                         $_
	                    Token::Operator                          ,
	                    Token::Number                            1
	                Token::Structure                     }
	        Token::Structure                     }
	    Token::Symbol                            @l
	    Token::Structure                         ;
};

# a block where perl starts a statement (control)
test_statement 'my @c = do { { $_, 1 } };', q{
	Statement::Variable
	    Token::Word                          my
	    Token::Symbol                            @c
	    Token::Operator                          =
	    Token::Word                              do
	    Structure::Block
	        Token::Structure                     {
	        Statement::Compound
	            Structure::Block
	                Token::Structure                     {
	                Statement
	                    Token::Magic                         $_
	                    Token::Operator                          ,
	                    Token::Number                            1
	                Token::Structure                     }
	        Token::Structure                     }
	    Token::Structure                         ;
};

# §60 -- the attributes of a LEXICAL sub: after `my sub NAME` (and `our` /
# `state`) a `:` starts the attribute list as after `sub NAME` (toke.c
# yyl_sub, the same path for both):
# `my $x = 43; my sub y :prototype() {$x} print y, "\n"` prints 43.
# the attribute is an Attribute
test_statement 'my sub y :prototype() {$x}', q{
	Statement::Sub
	    Token::Word                my
	    Token::Word                    sub
	    Token::Word                    y
	    Token::Operator                :
	    Token::Attribute               prototype()
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Symbol              $x
	        Token::Structure           }
};

# the attribute is an Attribute
test_statement 'state sub z :prototype($) { 1 }', q{
	Statement::Sub
	    Token::Word                state
	    Token::Word                    sub
	    Token::Word                    z
	    Token::Operator                :
	    Token::Attribute               prototype($)
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
};

# the attribute is an Attribute
test_statement 'our sub w :lvalue { $v }', q{
	Statement::Sub
	    Token::Word                our
	    Token::Word                    sub
	    Token::Word                    w
	    Token::Operator                :
	    Token::Attribute               lvalue
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Symbol              $v
	        Token::Structure           }
};

# the attribute is an Attribute
test_statement 'my sub u :prototype($) :lvalue { $v }', q{
	Statement::Sub
	    Token::Word                my
	    Token::Word                    sub
	    Token::Word                    u
	    Token::Operator                :
	    Token::Attribute               prototype($)
	    Token::Operator                :
	    Token::Attribute               lvalue
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Symbol              $v
	        Token::Structure           }
};

# the attribute is an Attribute (control)
test_statement 'sub n :prototype($) { 1 }', q{
	Statement::Sub
	    Token::Word                sub
	    Token::Word                    n
	    Token::Operator                :
	    Token::Attribute               prototype($)
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
};

# the attribute is an Attribute (control)
test_statement 'my $x : shared = 1;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $x
	    Token::Operator           :
	    Token::Attribute          shared
	    Token::Operator           =
	    Token::Number             1
	    Token::Structure          ;
};

# a ternary : after sub { } is an Operator (control)
test_statement 'my $r = $c ? sub { 1 } : 2;', q{
	Statement::Variable
	    Token::Word                my
	    Token::Symbol                  $r
	    Token::Operator                =
	    Token::Symbol                  $c
	    Token::Operator                ?
	    Token::Word                    sub
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	    Token::Operator                :
	    Token::Number                  2
	    Token::Structure               ;
};

# §61 -- a quote-like operator's name as the NAME of an element in a
# dereference block: perl reads an identifier straight after the { of a
# sigil (toke.c scan_ident), and a [ or { after it makes the block that
# element, keyword or not:
# `our %m = (q => 'r'); print ${m{q}}` prints r; `our @y = (5, 6); print ${y[1]}` prints 6.
# the name is a Word
test_statement '${m{q}}', q{
	Token::Cast                   $
	Structure::Block
	    Token::Structure              {
	    Statement
	        Token::Word                   m
	        Structure::Block
	            Token::Structure              {
	            Statement
	                Token::Word                   q
	            Token::Structure              }
	    Token::Structure              }
};

# the name is a Word
test_statement '${ m{q} }', q{
	Token::Cast                   $
	Structure::Block
	    Token::Structure              {
	    Statement
	        Token::Word                   m
	        Structure::Block
	            Token::Structure              {
	            Statement
	                Token::Word                   q
	            Token::Structure              }
	    Token::Structure              }
};

# the name is a Word
test_statement '${s{x}}', q{
	Token::Cast                   $
	Structure::Block
	    Token::Structure              {
	    Statement
	        Token::Word                   s
	        Structure::Block
	            Token::Structure              {
	            Statement
	                Token::Word                   x
	            Token::Structure              }
	    Token::Structure              }
};

# the name is a Word
test_statement '${y[1]}', q{
	Token::Cast                     $
	Structure::Block
	    Token::Structure                {
	    Statement
	        Token::Word                     y
	        Structure::Constructor
	            Token::Structure                [
	            Statement
	                Token::Number                   1
	            Token::Structure                ]
	    Token::Structure                }
};

# the name is a Word
test_statement '@{q[1, 2]}', q{
	Token::Cast                      @
	Structure::Block
	    Token::Structure                 {
	    Statement
	        Token::Word                      q
	        Structure::Constructor
	            Token::Structure                 [
	            Statement
	                Token::Number                    1
	                Token::Operator                  ,
	                Token::Number                    2
	            Token::Structure                 ]
	    Token::Structure                 }
};

# the name is a Word
test_statement '${tr{k}}', q{
	Token::Cast                   $
	Structure::Block
	    Token::Structure              {
	    Statement
	        Token::Word                   tr
	        Structure::Block
	            Token::Structure              {
	            Statement
	                Token::Word                   k
	            Token::Structure              }
	    Token::Structure              }
};

# the name is a Word
test_statement '${qw[1]}', q{
	Token::Cast                     $
	Structure::Block
	    Token::Structure                {
	    Statement
	        Token::Word                     qw
	        Structure::Constructor
	            Token::Structure                [
	            Statement
	                Token::Number                   1
	            Token::Structure                ]
	    Token::Structure                }
};

# the name is a Word
test_statement '%{qq{a}}', q{
	Token::Cast                   %
	Structure::Block
	    Token::Structure              {
	    Statement
	        Token::Word                   qq
	        Structure::Block
	            Token::Structure              {
	            Statement
	                Token::Word                   a
	            Token::Structure              }
	    Token::Structure              }
};

# the statement is not swallowed by an s{}{}
test_statement 'my $v = ${s{x}} . ${y[0]};', q{
	Statement::Variable
	    Token::Word                         my
	    Token::Symbol                           $v
	    Token::Operator                         =
	    Token::Cast                             $
	    Structure::Block
	        Token::Structure                    {
	        Statement
	            Token::Word                         s
	            Structure::Block
	                Token::Structure                    {
	                Statement
	                    Token::Word                         x
	                Token::Structure                    }
	        Token::Structure                    }
	    Token::Operator                         .
	    Token::Cast                             $
	    Structure::Block
	        Token::Structure                    {
	        Statement
	            Token::Word                         y
	            Structure::Constructor
	                Token::Structure                    [
	                Statement
	                    Token::Number                       0
	                Token::Structure                    ]
	        Token::Structure                    }
	    Token::Structure                        ;
};

# unchanged (control)
test_statement '${\ m{q}}', q{
	Token::Cast                   $
	Structure::Block
	    Token::Structure              {
	    Statement
	        Token::Cast                   \
	        Token::Regexp::Match              m{q}
	    Token::Structure              }
};

# unchanged (control)
test_statement 'm{q};', q{
	Token::Regexp::Match  m{q}
	Token::Structure          ;
};

# unchanged (control)
test_statement 's{x}{y};', q{
	Token::Regexp::Substitute  s{x}{y}
	Token::Structure               ;
};

# unchanged (control)
test_statement '$h{s} = 1;', q{
	Token::Symbol              $h
	Structure::Subscript
	    Token::Structure           {
	    Statement::Expression
	        Token::Word                s
	    Token::Structure           }
	Token::Operator                =
	Token::Number                  1
	Token::Structure               ;
};

# §62 -- a NEGATED package-qualified bareword: perl reads the minus, then
# the whole word, package part and all (toke.c yyl_hyphen: only a single
# letter before a non-word character is a filetest):
# `print -Foo::bar` prints -Foo::bar, or -3 when sub Foo::bar returns 3;
# `-CORE::log(...)` negates the builtin.
# the negated qualified name is one Word
test_statement 'print -Foo::bar, "\n";', q{
	Token::Word           print
	Token::Word               -Foo::bar
	Token::Operator           ,
	Token::Quote::Double      "\n"
	Token::Structure          ;
};

# the negated qualified name is one Word
test_statement 'my $v = -CORE::log(1);', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $v
	    Token::Operator                    =
	    Token::Word                        -CORE::log
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Number                  1
	        Token::Structure               )
	    Token::Structure                   ;
};

# the negated qualified name is one Word
test_statement 'print -foo::bar::baz;', q{
	Token::Word       print
	Token::Word           -foo::bar::baz
	Token::Structure      ;
};

# the negated qualified name is one Word
test_statement 'my %h = (-Foo::bar => 1);', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      %h
	    Token::Operator                    =
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Word                    -Foo::bar
	            Token::Operator                =>
	            Token::Number                  1
	        Token::Structure               )
	    Token::Structure                   ;
};

# the negated qualified name is one Word
test_statement 'print -Foo::;', q{
	Token::Word       print
	Token::Word           -Foo::
	Token::Structure      ;
};

# the negated qualified name is one Word
test_statement 'f(-a::b);', q{
	Token::Word                f
	Structure::List
	    Token::Structure           (
	    Statement::Expression
	        Token::Word                -a::b
	    Token::Structure           )
	Token::Structure               ;
};

# unchanged (control)
test_statement 'print -e::foo;', q{
	Token::Word       print
	Token::Operator       -e
	Token::Word           ::foo
	Token::Structure      ;
};

# unchanged (control)
test_statement 'print - Foo::bar;', q{
	Token::Word       print
	Token::Operator       -
	Token::Word           Foo::bar
	Token::Structure      ;
};

# unchanged (control)
test_statement 'print -foo;', q{
	Token::Word       print
	Token::Word           -foo
	Token::Structure      ;
};

# unchanged (control)
test_statement '$x-Foo::bar;', q{
	Token::Symbol     $x
	Token::Operator       -
	Token::Word           Foo::bar
	Token::Structure      ;
};

# §63 -- x and x<digits> right after the } of a block that ends a
# statement or takes a list: perl reads x3 as the repetition operator
# only where it expects an operator (toke.c: case 'x' tests
# PL_expect == XOPERATOR); after a sub definition, a bare block, BEGIN,
# a compound statement's block or a map / grep / sort block it expects a
# statement or a term, so the word is a call:
# `sub x3 { print "called\n" } x3();` prints called.
# the word after the block is a Word, not the x operator
test_document 'sub x3 { 1 } x3();', q{
	Statement::Sub
	    Token::Word                sub
	    Token::Word                    x3
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	Statement
	    Token::Word                x3
	    Structure::List
	        Token::Structure           (
	        Token::Structure           )
	    Token::Structure               ;
};

# the word after the block is a Word, not the x operator
test_document 'sub x64 { 1 } x64 1;', q{
	Statement::Sub
	    Token::Word                sub
	    Token::Word                    x64
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	Statement
	    Token::Word                x64
	    Token::Number                  1
	    Token::Structure               ;
};

# the word after the block is a Word, not the x operator
test_statement 'my @m = map { 1 } x3();', q{
	Statement::Variable
	    Token::Word                my
	    Token::Symbol                  @m
	    Token::Operator                =
	    Token::Word                    map
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	    Token::Word                    x3
	    Structure::List
	        Token::Structure           (
	        Token::Structure           )
	    Token::Structure               ;
};

# the word after the block is a Word, not the x operator
test_document 'BEGIN { 1 } x3();', q{
	Statement::Scheduled
	    Token::Word                BEGIN
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	Statement
	    Token::Word                x3
	    Structure::List
	        Token::Structure           (
	        Token::Structure           )
	    Token::Structure               ;
};

# the word after the block is a Word, not the x operator
test_document '{ 1 } x3();', q{
	Statement::Compound
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	Statement
	    Token::Word                x3
	    Structure::List
	        Token::Structure           (
	        Token::Structure           )
	    Token::Structure               ;
};

# the word after the block is a Word, not the x operator
test_document 'if (1) { 2 } x3();', q{
	Statement::Compound
	    Token::Word                    if
	    Structure::Condition
	        Token::Structure               (
	        Statement::Expression
	            Token::Number                  1
	        Token::Structure               )
	    Structure::Block
	        Token::Structure               {
	        Statement
	            Token::Number                  2
	        Token::Structure               }
	Statement
	    Token::Word                    x3
	    Structure::List
	        Token::Structure               (
	        Token::Structure               )
	    Token::Structure                   ;
};

# the word after the block is a Word, not the x operator
test_document 'for my $i (1) { } x3();', q{
	Statement::Compound
	    Token::Word                for
	    Token::Word                    my
	    Token::Symbol                  $i
	    Structure::List
	        Token::Structure           (
	        Statement
	            Token::Number              1
	        Token::Structure           )
	    Structure::Block
	        Token::Structure           {
	        Token::Structure           }
	Statement
	    Token::Word                x3
	    Structure::List
	        Token::Structure           (
	        Token::Structure           )
	    Token::Structure               ;
};

# the word after the block is a Word, not the x operator
test_document 'sub z :lvalue { 1 } x3();', q{
	Statement::Sub
	    Token::Word                sub
	    Token::Word                    z
	    Token::Operator                :
	    Token::Attribute               lvalue
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	Statement
	    Token::Word                x3
	    Structure::List
	        Token::Structure           (
	        Token::Structure           )
	    Token::Structure               ;
};

# the word after the block is a Word, not the x operator
test_document 'sub q2 ($) { 1 } x3();', q{
	Statement::Sub
	    Token::Word                sub
	    Token::Word                    q2
	    Token::Prototype               ($)
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	Statement
	    Token::Word                x3
	    Structure::List
	        Token::Structure           (
	        Token::Structure           )
	    Token::Structure               ;
};

# the word after the block is a Word, not the x operator
test_document 'sub g :lvalue ($x) { 1 } x3();', q{
	Statement::Sub
	    Token::Word                    sub
	    Token::Word                        g
	    Token::Operator                    :
	    Token::Attribute                   lvalue
	    Structure::Signature
	        Token::Structure               (
	        Statement::Expression
	            Token::Symbol                  $x
	        Token::Structure               )
	    Structure::Block
	        Token::Structure               {
	        Statement
	            Token::Number                  1
	        Token::Structure               }
	Statement
	    Token::Word                    x3
	    Structure::List
	        Token::Structure               (
	        Token::Structure               )
	    Token::Structure                   ;
};

# a filetest starts the next statement
test_document 'if (1) { 2 } -e $f;', q{
	Statement::Compound
	    Token::Word                    if
	    Structure::Condition
	        Token::Structure               (
	        Statement::Expression
	            Token::Number                  1
	        Token::Structure               )
	    Structure::Block
	        Token::Structure               {
	        Statement
	            Token::Number                  2
	        Token::Structure               }
	Statement
	    Token::Operator                -e
	    Token::Symbol                      $f
	    Token::Structure                   ;
};

# the x operator (control)
test_statement '$a x3;', q{
	Token::Symbol     $a
	Token::Operator       x
	Token::Number         3
	Token::Structure      ;
};

# the x operator (control)
test_statement 'my $s = do { "a" } x3;', q{
	Statement::Variable
	    Token::Word                       my
	    Token::Symbol                         $s
	    Token::Operator                       =
	    Token::Word                           do
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Quote::Double              "a"
	        Token::Structure                  }
	    Token::Operator                       x
	    Token::Number                         3
	    Token::Structure                      ;
};

# the x operator (control)
test_statement 'my $h = { a => 1 } x 2;', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $h
	    Token::Operator                    =
	    Structure::Constructor
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	            Token::Operator                =>
	            Token::Number                  1
	        Token::Structure               }
	    Token::Operator                    x
	    Token::Number                      2
	    Token::Structure                   ;
};

# the x operator (control)
test_statement 'my $c = sub ($) { 1 } x 2;', q{
	Statement::Variable
	    Token::Word                my
	    Token::Symbol                  $c
	    Token::Operator                =
	    Token::Word                    sub
	    Token::Prototype               ($)
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	    Token::Operator                x
	    Token::Number                  2
	    Token::Structure               ;
};

# the x operator (control)
test_statement 'my @l = (1, 2) x3;', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      @l
	    Token::Operator                    =
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Number                  1
	            Token::Operator                ,
	            Token::Number                  2
	        Token::Structure               )
	    Token::Operator                    x
	    Token::Number                      3
	    Token::Structure                   ;
};

# the x operator (control)
test_statement '$h{a} x3;', q{
	Token::Symbol              $h
	Structure::Subscript
	    Token::Structure           {
	    Statement::Expression
	        Token::Word                a
	    Token::Structure           }
	Token::Operator                x
	Token::Number                  3
	Token::Structure               ;
};

# a subtraction (control)
test_statement 'my $v = do { 5 } -1;', q{
	Statement::Variable
	    Token::Word                my
	    Token::Symbol                  $v
	    Token::Operator                =
	    Token::Word                    do
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              5
	        Token::Structure           }
	    Token::Operator                -
	    Token::Number                  1
	    Token::Structure               ;
};

# §64 -- __DATA__ or __END__ before a fat comma is a word: perl tests for
# => right after a word before it looks the word up as a keyword (toke.c
# yyl_keylookup), so `our %K = ( __DATA__ => 2 )` is a hash with the key
# __DATA__, and the rest of the file is still code.
# __DATA__ => and __END__ => at the start of a line in a list: the words before => are Words, not Separators
test_document q{
	our %K = (
	  __DATA__ => 2,
	  __END__  => 3,
	);
	print 1;
}, q{
	Statement::Variable
	    Token::Word                    our
	    Token::Symbol                      %K
	    Token::Operator                    =
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Word                    __DATA__
	            Token::Operator                =>
	            Token::Number                  2
	            Token::Operator                ,
	            Token::Word                    __END__
	            Token::Operator                =>
	            Token::Number                  3
	            Token::Operator                ,
	        Token::Structure               )
	    Token::Structure                   ;
	Statement
	    Token::Word                    print
	    Token::Number                      1
	    Token::Structure                   ;
};

# (__END__ => 3): the word before => is a Word, not a Separator
test_document 'my @l = (__END__ => 3); print 1;', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      @l
	    Token::Operator                    =
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Word                    __END__
	            Token::Operator                =>
	            Token::Number                  3
	        Token::Structure               )
	    Token::Structure                   ;
	Statement
	    Token::Word                    print
	    Token::Number                      1
	    Token::Structure                   ;
};

# __DATA__=> without a space: the word before => is a Word, not a Separator
test_document q{
	my %h = (x => 1,
	__DATA__=>5);
}, q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      %h
	    Token::Operator                    =
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Word                    x
	            Token::Operator                =>
	            Token::Number                  1
	            Token::Operator                ,
	            Token::Word                    __DATA__
	            Token::Operator                =>
	            Token::Number                  5
	        Token::Structure               )
	    Token::Structure                   ;
};

# __END__ and a tab before =>: the word before => is a Word, not a Separator
test_document q{
	my %h = (x => 1,
	__END__	=> 6);
}, q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      %h
	    Token::Operator                    =
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Word                    x
	            Token::Operator                =>
	            Token::Number                  1
	            Token::Operator                ,
	            Token::Word                    __END__
	            Token::Operator                =>
	            Token::Number                  6
	        Token::Structure               )
	    Token::Structure                   ;
};

# the data section starts (control): Separator=__DATA__
test_document q{
	print 1;
	__DATA__
	x => 1
}, q{
	Statement
	    Token::Word           print
	    Token::Number             1
	    Token::Structure          ;
	Statement::Data
	    Token::Separator      __DATA__
	    Token::Data:              "x => 1\n"
};

# the data section starts (control): Separator=__END__
test_document q{
	print 1;
	__END__ junk => 1
}, q{
	Statement
	    Token::Word           print
	    Token::Number             1
	    Token::Structure          ;
	Statement::End
	    Token::Separator      __END__
};

# §65 -- a CR in the source is a character of the program: perl reads a
# CR inside a string literal or the __DATA__ section as itself
# (`eval "'a\r\nb'"` has length 4), and converts only the CR LF line
# ends inside a here-doc body or a multi-line literal of a source FILE.
# PPI rewrites every CR LF, CR CR LF and lone CR of the source to LF
# before it tokenizes, so no token can hold a CR.  That normalisation is
# PPI's documented behaviour (t/06_round_trip.t compares against it), so
# the fix is an opt-in: PPI::Document->new(\$source, keep_line_endings => 1)
# tokenizes the source as it is, lines ending at LF -- a lone CR is a
# character, as for perl, and a CR LF ends a here-doc's terminator line.
{
	is cr_token(
		"my \$x = q{a\r\nb};\n",
		'Quote::Literal',
		keep_line_endings => 1
	  ),
	  "q{a\r\nb}", 'a CR LF inside q{}: the token keeps the CR';
	is cr_token(
		"my \$y = \"c\rd\";\n",
		'Quote::Double',
		keep_line_endings => 1
	  ),
	  "\"c\rd\"", 'a lone CR inside "": the token keeps the CR';
	is cr_token( "print 1;\n__DATA__\nj\r\nk\n", 'Data',
		keep_line_endings => 1 ), "j\r\nk\n",
	  'a CR LF in the __DATA__ section: the token keeps the CR';
	is cr_token( "print 1;\r\n__END__\r\nz\r\n", 'End',
		keep_line_endings => 1 ), "z\r\n",
	  'a CR LF after __END__: the token keeps the CR';
	{
		my $doc =
		  PPI::Document->new( \"my \$v = <<\"T\";\r\nx\r\nT\r\nprint 1;\r\n",
			keep_line_endings => 1 );
		my ($heredoc) = grep { $_->isa('PPI::Token::HereDoc') } $doc->tokens;
		is join( '|', $heredoc->heredoc ), "x\r\n",
		  'a CR LF here-doc: the body keeps the CR';
	}
	{
		my $source =
"my \$a = \"c\rd\";\r\n# note\r\nmy \$b = <<'E';\r\nq\rr\r\nE\r\nprint 1;\r\n__END__\r\nz\r\n";
		my $doc = PPI::Document->new( \$source, keep_line_endings => 1 );
		is $doc->serialize, $source,
		  'keep_line_endings: the document serializes to the exact bytes';
	}
	is
	  scalar PPI::Document->new( \"# a\rprint 2;\nprint 3;\n",
		keep_line_endings => 1 )->schildren, 1,
	  'a lone CR does not end a comment (perl reads lines at LF)';
	{
		my $doc = PPI::Document->new( \"my \$a = 1;\rmy \$b = 2;\nmy \$c;\n",
			keep_line_endings => 1 );
		my ($symbol) =
		  grep { $_->isa('PPI::Token::Symbol') && $_->content eq '$b' }
		  $doc->tokens;
		is $symbol->line_number, 1, 'a lone CR does not start a line';
	}
}

sub cr_token {
	my ( $code, $class, @options ) = @_;
	my $doc = PPI::Document->new( \$code, @options ) or return '';
	my ($token) = grep { $_->isa("PPI::Token::$class") } $doc->tokens;
	return $token ? $token->content : '';
}
is
  scalar( grep { $_->isa('PPI::Statement') }
	  PPI::Document->new( \"my \$a = 1;\r\nmy \$b = 2;\r\n" )->children ), 2,
  'CR LF line ends still end lines (control)';
is scalar PPI::Document->new( \"my \$v = <<\"T\";\r\nx\r\nT\r\nprint 1;\r\n",
	keep_line_endings => 1 )->schildren, 2,
  'a CR LF here-doc: TERM CR LF ends it, the next statement is its own';
is cr_token( "my \$x = q{a\r\nb};\n", 'Quote' ), "q{a\nb}",
  'without keep_line_endings the source is normalised to LF (control)';

# §66 -- x<digits> where perl expects a TERM: perl reads x3 as the
# repetition operator x 3 only where it expects an operator (toke.c:
# case 'x' tests PL_expect == XOPERATOR).  After a builtin that takes
# an operand (print, return, sort, defined, the if of a statement
# modifier, ...) it expects a term; in the filehandle slot of
# print $fh LIST it reads the whole word after the handle (toke.c, case
# '$': only a binary-operator keyword such as x itself keeps the
# operator); and a number is never followed by an opening paren, so
# x3() is a call wherever it stands:
# `sub x3 { "X3" } print STDOUT x3(), "\n";` prints X3.
# Word=x64, not the x operator
test_statement 'print x64(), "\n";', q{
	Token::Word           print
	Token::Word               x64
	Structure::List
	    Token::Structure      (
	    Token::Structure      )
	Token::Operator           ,
	Token::Quote::Double      "\n"
	Token::Structure          ;
};

# Word=x3, not the x operator
test_statement 'print STDOUT x3(), "\n";', q{
	Token::Word           print
	Token::Word               STDOUT
	Token::Word               x3
	Structure::List
	    Token::Structure      (
	    Token::Structure      )
	Token::Operator           ,
	Token::Quote::Double      "\n"
	Token::Structure          ;
};

# Word=x3, not the x operator
test_statement 'print x3() x2;', q{
	Token::Word           print
	Token::Word               x3
	Structure::List
	    Token::Structure      (
	    Token::Structure      )
	Token::Operator           x
	Token::Number             2
	Token::Structure          ;
};

# Word=x3, not the x operator
test_statement 'print $fh x3();', q{
	Token::Word           print
	Token::Symbol             $fh
	Token::Word               x3
	Structure::List
	    Token::Structure      (
	    Token::Structure      )
	Token::Structure          ;
};

# Word=x3, not the x operator
test_statement 'print $fh x3;', q{
	Token::Word       print
	Token::Symbol         $fh
	Token::Word           x3
	Token::Structure      ;
};

# Word=x3, not the x operator
test_statement 'say STDERR x3();', q{
	Token::Word           say
	Token::Word               STDERR
	Token::Word               x3
	Structure::List
	    Token::Structure      (
	    Token::Structure      )
	Token::Structure          ;
};

# Word=x3, not the x operator
test_statement 'return x3();', q{
	Statement::Break
	    Token::Word               return
	    Token::Word                   x3
	    Structure::List
	        Token::Structure          (
	        Token::Structure          )
	    Token::Structure              ;
};

# Word=x3, not the x operator
test_statement 'my @s = sort x3 @l;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             @s
	    Token::Operator           =
	    Token::Word               sort
	    Token::Word               x3
	    Token::Symbol             @l
	    Token::Structure          ;
};

# Word=x3, not the x operator
test_statement 'print 1 if x3();', q{
	Token::Word           print
	Token::Number             1
	Token::Word               if
	Token::Word               x3
	Structure::List
	    Token::Structure      (
	    Token::Structure      )
	Token::Structure          ;
};

# Word=x3, not the x operator
test_statement 'my $d = defined x3();', q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 $d
	    Token::Operator               =
	    Token::Word                   defined
	    Token::Word                   x3
	    Structure::List
	        Token::Structure          (
	        Token::Structure          )
	    Token::Structure              ;
};

# Word=x3, not the x operator
test_statement 'print x3 1;', q{
	Token::Word       print
	Token::Word           x3
	Token::Number         1
	Token::Structure      ;
};

# Word=x, not the x operator
test_statement 'print x 3;', q{
	Token::Word       print
	Token::Word           x
	Token::Number         3
	Token::Structure      ;
};

# Word=x3, not the x operator
test_statement 'CORE::print x3();', q{
	Token::Word           CORE::print
	Token::Word               x3
	Structure::List
	    Token::Structure      (
	    Token::Structure      )
	Token::Structure          ;
};

# Word=x3, not the x operator
test_statement 'foo x3();', q{
	Token::Word           foo
	Token::Word               x3
	Structure::List
	    Token::Structure      (
	    Token::Structure      )
	Token::Structure          ;
};

# the x operator (control)
test_statement 'print $s x 3;', q{
	Token::Word       print
	Token::Symbol         $s
	Token::Operator       x
	Token::Number         3
	Token::Structure      ;
};

# the keyword x after a bareword handle: PPI keeps the x operator, but perl
# rejects this line (it takes x for a word, then finds 3)
test_statement 'print STDOUT x 3;', q{
	Token::Word       print
	Token::Word           STDOUT
	Token::Operator       x
	Token::Number         3
	Token::Structure      ;
};

# x3 after a constant C: the x operator (if C is not a constant, perl
# reads C x3 as the method call 'x3'->C)
test_statement 'print C x3;', q{
	Token::Word       print
	Token::Word           C
	Token::Operator       x
	Token::Number         3
	Token::Structure      ;
};

# the x operator (control)
test_statement 'print "a" x3;', q{
	Token::Word           print
	Token::Quote::Double      "a"
	Token::Operator           x
	Token::Number             3
	Token::Structure          ;
};

# the x operator (control)
test_statement 'print STDOUT "a" x3;', q{
	Token::Word           print
	Token::Word               STDOUT
	Token::Quote::Double      "a"
	Token::Operator           x
	Token::Number             3
	Token::Structure          ;
};

# the x operator (control)
test_statement 'my @r = (1) x3;', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      @r
	    Token::Operator                    =
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Number                  1
	        Token::Structure               )
	    Token::Operator                    x
	    Token::Number                      3
	    Token::Structure                   ;
};

# the x operator (control)
test_statement 'print time x 3;', q{
	Token::Word       print
	Token::Word           time
	Token::Operator       x
	Token::Number         3
	Token::Structure      ;
};

# the x operator (control)
test_statement 'print __PACKAGE__ x 2;', q{
	Token::Word       print
	Token::Word           __PACKAGE__
	Token::Operator       x
	Token::Number         2
	Token::Structure      ;
};

# the x operator (control)
test_statement '$o->print x 3;', q{
	Token::Symbol     $o
	Token::Operator       ->
	Token::Word           print
	Token::Operator       x
	Token::Number         3
	Token::Structure      ;
};

# the x operator (control)
test_statement 'print $s x$n;', q{
	Token::Word       print
	Token::Symbol         $s
	Token::Operator       x
	Token::Symbol         $n
	Token::Structure      ;
};

# the x operator (control)
test_statement 'print {$fh} "a" x3;', q{
	Token::Word            print
	Structure::Block
	    Token::Structure       {
	    Statement
	        Token::Symbol          $fh
	    Token::Structure       }
	Token::Quote::Double       "a"
	Token::Operator            x
	Token::Number              3
	Token::Structure           ;
};

# the x operator (control)
test_statement 'my $r = $s x (3);', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $r
	    Token::Operator                    =
	    Token::Symbol                      $s
	    Token::Operator                    x
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Number                  3
	        Token::Structure               )
	    Token::Structure                   ;
};

# §67 -- the first { inside an anonymous array or hash constructor is an
# anonymous hash, whatever follows it: perl expects a term after [ (and
# after the { of an anonymous hash), and where it expects a term a { is
# always an anonymous hash (toke.c yyl_leftcurly: XTERM makes HASHBRACK;
# the look-ahead that tells a block from a hash runs only where a
# statement or a block may start):
# `my $r = [ { \1, "abc" } ]; print ref $r->[0];` prints HASH.
# the { inside the constructor is an anonymous hash
test_statement 'my @t = ( [ { \1 , "abc" } => "x" ] );', q{
	Statement::Variable
	    Token::Word                                       my
	    Token::Symbol                                         @t
	    Token::Operator                                       =
	    Structure::List
	        Token::Structure                                  (
	        Statement
	            Structure::Constructor
	                Token::Structure                                  [
	                Statement
	                    Structure::Constructor
	                        Token::Structure                                  {
	                        Statement
	                            Token::Cast                                       \
	                            Token::Number                                     1
	                            Token::Operator                                   ,
	                            Token::Quote::Double                              "abc"
	                        Token::Structure                                  }
	                    Token::Operator                                   =>
	                    Token::Quote::Double                              "x"
	                Token::Structure                                  ]
	        Token::Structure                                  )
	    Token::Structure                                      ;
};

# the { inside the constructor is an anonymous hash
test_statement 'my $r = [ { $x, 1 } ];', q{
	Statement::Variable
	    Token::Word                          my
	    Token::Symbol                            $r
	    Token::Operator                          =
	    Structure::Constructor
	        Token::Structure                     [
	        Statement
	            Structure::Constructor
	                Token::Structure                     {
	                Statement
	                    Token::Symbol                        $x
	                    Token::Operator                      ,
	                    Token::Number                        1
	                Token::Structure                     }
	        Token::Structure                     ]
	    Token::Structure                         ;
};

# the { inside the constructor is an anonymous hash
test_statement 'my $r = [ { foo(), 1 } ];', q{
	Statement::Variable
	    Token::Word                               my
	    Token::Symbol                                 $r
	    Token::Operator                               =
	    Structure::Constructor
	        Token::Structure                          [
	        Statement
	            Structure::Constructor
	                Token::Structure                          {
	                Statement
	                    Token::Word                               foo
	                    Structure::List
	                        Token::Structure                          (
	                        Token::Structure                          )
	                    Token::Operator                           ,
	                    Token::Number                             1
	                Token::Structure                          }
	        Token::Structure                          ]
	    Token::Structure                              ;
};

# the { inside the constructor is an anonymous hash
test_statement 'my $r = [ { %h } ];', q{
	Statement::Variable
	    Token::Word                         my
	    Token::Symbol                           $r
	    Token::Operator                         =
	    Structure::Constructor
	        Token::Structure                    [
	        Statement
	            Structure::Constructor
	                Token::Structure                    {
	                Statement
	                    Token::Symbol                       %h
	                Token::Structure                    }
	        Token::Structure                    ]
	    Token::Structure                        ;
};

# the { inside the constructor is an anonymous hash
test_statement 'my $r = [ { %$h, a => 1 } ];', q{
	Statement::Variable
	    Token::Word                          my
	    Token::Symbol                            $r
	    Token::Operator                          =
	    Structure::Constructor
	        Token::Structure                     [
	        Statement
	            Structure::Constructor
	                Token::Structure                     {
	                Statement
	                    Token::Cast                          %
	                    Token::Symbol                        $h
	                    Token::Operator                      ,
	                    Token::Word                          a
	                    Token::Operator                      =>
	                    Token::Number                        1
	                Token::Structure                     }
	        Token::Structure                     ]
	    Token::Structure                         ;
};

# the { inside the constructor is an anonymous hash
test_statement 'my $r = [ { lc($x), 1 } ];', q{
	Statement::Variable
	    Token::Word                                    my
	    Token::Symbol                                      $r
	    Token::Operator                                    =
	    Structure::Constructor
	        Token::Structure                               [
	        Statement
	            Structure::Constructor
	                Token::Structure                               {
	                Statement
	                    Token::Word                                    lc
	                    Structure::List
	                        Token::Structure                               (
	                        Statement::Expression
	                            Token::Symbol                                  $x
	                        Token::Structure                               )
	                    Token::Operator                                ,
	                    Token::Number                                  1
	                Token::Structure                               }
	        Token::Structure                               ]
	    Token::Structure                                   ;
};

# the { inside the constructor is an anonymous hash
test_statement 'my $r = { { %$h } => 1 };', q{
	Statement::Variable
	    Token::Word                         my
	    Token::Symbol                           $r
	    Token::Operator                         =
	    Structure::Constructor
	        Token::Structure                    {
	        Statement
	            Structure::Constructor
	                Token::Structure                    {
	                Statement
	                    Token::Cast                         %
	                    Token::Symbol                       $h
	                Token::Structure                    }
	            Token::Operator                     =>
	            Token::Number                       1
	        Token::Structure                    }
	    Token::Structure                        ;
};

# PPI::Structure::Constructor (control)
test_statement 'my $r = [ { "abc", 1 } ];', q{
	Statement::Variable
	    Token::Word                               my
	    Token::Symbol                                 $r
	    Token::Operator                               =
	    Structure::Constructor
	        Token::Structure                          [
	        Statement
	            Structure::Constructor
	                Token::Structure                          {
	                Statement
	                    Token::Quote::Double                      "abc"
	                    Token::Operator                           ,
	                    Token::Number                             1
	                Token::Structure                          }
	        Token::Structure                          ]
	    Token::Structure                              ;
};

# PPI::Structure::Constructor (control)
test_statement 'my $r = [ {} ];', q{
	Statement::Variable
	    Token::Word                         my
	    Token::Symbol                           $r
	    Token::Operator                         =
	    Structure::Constructor
	        Token::Structure                    [
	        Statement
	            Structure::Constructor
	                Token::Structure                    {
	                Token::Structure                    }
	        Token::Structure                    ]
	    Token::Structure                        ;
};

# PPI::Structure::Block (control)
test_statement 'my $r = [ do { "abc", 1 } ];', q{
	Statement::Variable
	    Token::Word                               my
	    Token::Symbol                                 $r
	    Token::Operator                               =
	    Structure::Constructor
	        Token::Structure                          [
	        Statement
	            Token::Word                               do
	            Structure::Block
	                Token::Structure                          {
	                Statement
	                    Token::Quote::Double                      "abc"
	                    Token::Operator                               ,
	                    Token::Number                                 1
	                Token::Structure                          }
	        Token::Structure                          ]
	    Token::Structure                              ;
};

# PPI::Structure::Block (control)
test_statement 'my $r = [ sub { 1 } ];', q{
	Statement::Variable
	    Token::Word                        my
	    Token::Symbol                          $r
	    Token::Operator                        =
	    Structure::Constructor
	        Token::Structure                   [
	        Statement
	            Token::Word                        sub
	            Structure::Block
	                Token::Structure                   {
	                Statement
	                    Token::Number                      1
	                Token::Structure                   }
	        Token::Structure                   ]
	    Token::Structure                       ;
};

# PPI::Structure::Block (control)
test_statement 'my $r = [ eval { 1 } ];', q{
	Statement::Variable
	    Token::Word                        my
	    Token::Symbol                          $r
	    Token::Operator                        =
	    Structure::Constructor
	        Token::Structure                   [
	        Statement
	            Token::Word                        eval
	            Structure::Block
	                Token::Structure                   {
	                Statement
	                    Token::Number                      1
	                Token::Structure                   }
	        Token::Structure                   ]
	    Token::Structure                       ;
};

# PPI::Structure::Block (control)
test_statement 'my $r = [ map { $_ } @l ];', q{
	Statement::Variable
	    Token::Word                       my
	    Token::Symbol                         $r
	    Token::Operator                       =
	    Structure::Constructor
	        Token::Structure                  [
	        Statement
	            Token::Word                       map
	            Structure::Block
	                Token::Structure                  {
	                Statement
	                    Token::Magic                      $_
	                Token::Structure                  }
	            Token::Symbol                     @l
	        Token::Structure                  ]
	    Token::Structure                      ;
};

# PPI::Structure::Block (control)
test_statement 'my $r = [ grep { $_, 1 } @l ];', q{
	Statement::Variable
	    Token::Word                          my
	    Token::Symbol                            $r
	    Token::Operator                          =
	    Structure::Constructor
	        Token::Structure                     [
	        Statement
	            Token::Word                          grep
	            Structure::Block
	                Token::Structure                     {
	                Statement
	                    Token::Magic                         $_
	                    Token::Operator                          ,
	                    Token::Number                            1
	                Token::Structure                     }
	            Token::Symbol                        @l
	        Token::Structure                     ]
	    Token::Structure                         ;
};

# §68 -- __FILE__, __LINE__, __PACKAGE__, __SUB__ and __CLASS__ take no
# operand: each is a whole term (toke.c FUN0OP / FUN0: PL_expect =
# XOPERATOR after it), so what follows is an operator -- a - before a
# digit subtracts, a . before a digit concatenates, a % or a * is the
# arithmetic operator:
# `print __LINE__-1, " ", __FILE__.1, "\n";` prints `0 -e1` under -e.
# Operator=- after the term
test_statement 'print __LINE__-1;', q{
	Token::Word       print
	Token::Word           __LINE__
	Token::Operator       -
	Token::Number         1
	Token::Structure      ;
};

# Operator=- after the term
test_statement 'my $l = __LINE__ -1;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $l
	    Token::Operator           =
	    Token::Word               __LINE__
	    Token::Operator           -
	    Token::Number             1
	    Token::Structure          ;
};

# Operator=- after the term
test_statement 'is( $@, sprintf("%d", __LINE__ -1) );', q{
	Token::Word                           is
	Structure::List
	    Token::Structure                      (
	    Statement::Expression
	        Token::Magic                          $@
	        Token::Operator                       ,
	        Token::Word                           sprintf
	        Structure::List
	            Token::Structure                      (
	            Statement::Expression
	                Token::Quote::Double                  "%d"
	                Token::Operator                       ,
	                Token::Word                           __LINE__
	                Token::Operator                       -
	                Token::Number                         1
	            Token::Structure                      )
	    Token::Structure                      )
	Token::Structure                          ;
};

# Operator=- after the term
test_statement 'my $n = __PACKAGE__-1;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $n
	    Token::Operator           =
	    Token::Word               __PACKAGE__
	    Token::Operator           -
	    Token::Number             1
	    Token::Structure          ;
};

# Operator=- after the term
test_statement 'my $n = __SUB__-1;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $n
	    Token::Operator           =
	    Token::Word               __SUB__
	    Token::Operator           -
	    Token::Number             1
	    Token::Structure          ;
};

# Operator=- after the term
test_statement 'my $n = __CLASS__-1;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $n
	    Token::Operator           =
	    Token::Word               __CLASS__
	    Token::Operator           -
	    Token::Number             1
	    Token::Structure          ;
};

# Operator=. after the term
test_statement 'print __FILE__.1;', q{
	Token::Word       print
	Token::Word           __FILE__
	Token::Operator       .
	Token::Number         1
	Token::Structure      ;
};

# Operator=. after the term
test_statement 'print __FILE__ .1;', q{
	Token::Word       print
	Token::Word           __FILE__
	Token::Operator       .
	Token::Number         1
	Token::Structure      ;
};

# Operator=. after the term
test_statement 'print __LINE__.5;', q{
	Token::Word       print
	Token::Word           __LINE__
	Token::Operator       .
	Token::Number         5
	Token::Structure      ;
};

# Operator=% after the term
test_statement 'print __LINE__ %h;', q{
	Token::Word       print
	Token::Word           __LINE__
	Token::Operator       %
	Token::Word           h
	Token::Structure      ;
};

# Operator=* after the term
test_statement 'print __LINE__ *f();', q{
	Token::Word           print
	Token::Word               __LINE__
	Token::Operator           *
	Token::Word               f
	Structure::List
	    Token::Structure      (
	    Token::Structure      )
	Token::Structure          ;
};

# Operator=- (control)
test_statement 'print time-1;', q{
	Token::Word       print
	Token::Word           time
	Token::Operator       -
	Token::Number         1
	Token::Structure      ;
};

# Operator=- (control)
test_statement 'print __LINE__ - 1;', q{
	Token::Word       print
	Token::Word           __LINE__
	Token::Operator       -
	Token::Number         1
	Token::Structure      ;
};

# Number=-1 (control)
test_statement 'print __LINE__, -1;', q{
	Token::Word       print
	Token::Word           __LINE__
	Token::Operator       ,
	Token::Number         -1
	Token::Structure      ;
};

# Number=-1 (control)
test_statement 'print -1;', q{
	Token::Word       print
	Token::Number         -1
	Token::Structure      ;
};

# Operator=x (control)
test_statement 'print __LINE__ x2;', q{
	Token::Word       print
	Token::Word           __LINE__
	Token::Operator       x
	Token::Number         2
	Token::Structure      ;
};

# Operator=/ (control)
test_statement 'print __LINE__ / 2;', q{
	Token::Word       print
	Token::Word           __LINE__
	Token::Operator       /
	Token::Number         2
	Token::Structure      ;
};

# Operator=-> (control)
test_statement 'print __PACKAGE__->can("f");', q{
	Token::Word                   print
	Token::Word                       __PACKAGE__
	Token::Operator                   ->
	Token::Word                       can
	Structure::List
	    Token::Structure              (
	    Statement::Expression
	        Token::Quote::Double          "f"
	    Token::Structure              )
	Token::Structure                  ;
};

# §69 -- << after a TERM is the left shift: a here-doc starts only where
# perl expects a term (toke.c yyl_leftpointy: under XOPERATOR << is
# SHop(OP_LEFT_SHIFT); scan_heredoc runs otherwise), so after a number,
# a variable, a ), a ], the } of a subscript, a method name, a postfix
# ++ or a string, <<NAME is a shift by a call of NAME:
# `my $n = (1<<index("ab","b")); print $n;` prints 2.  (In the
# filehandle slot of print $fh <<EOT the here-doc stays, as for perl.)
# the left shift, not a here-doc
test_statement 'my $n = (1<<index("ab","a"));', q{
	Statement::Variable
	    Token::Word                               my
	    Token::Symbol                                 $n
	    Token::Operator                               =
	    Structure::List
	        Token::Structure                          (
	        Statement::Expression
	            Token::Number                             1
	            Token::Operator                           <<
	            Token::Word                               index
	            Structure::List
	                Token::Structure                          (
	                Statement::Expression
	                    Token::Quote::Double                      "ab"
	                    Token::Operator                           ,
	                    Token::Quote::Double                      "a"
	                Token::Structure                          )
	        Token::Structure                          )
	    Token::Structure                              ;
};

# the left shift, not a here-doc
test_statement 'my $n = 1<<length("ab");', q{
	Statement::Variable
	    Token::Word                       my
	    Token::Symbol                         $n
	    Token::Operator                       =
	    Token::Number                         1
	    Token::Operator                       <<
	    Token::Word                           length
	    Structure::List
	        Token::Structure                  (
	        Statement::Expression
	            Token::Quote::Double              "ab"
	        Token::Structure                  )
	    Token::Structure                      ;
};

# the left shift, not a here-doc
test_statement 'my $n = $x<<f();', q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 $n
	    Token::Operator               =
	    Token::Symbol                 $x
	    Token::Operator               <<
	    Token::Word                   f
	    Structure::List
	        Token::Structure          (
	        Token::Structure          )
	    Token::Structure              ;
};

# the left shift, not a here-doc
test_statement 'my $n = 1 <<f();', q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 $n
	    Token::Operator               =
	    Token::Number                 1
	    Token::Operator               <<
	    Token::Word                   f
	    Structure::List
	        Token::Structure          (
	        Token::Structure          )
	    Token::Structure              ;
};

# the left shift, not a here-doc
test_statement 'my $n = 1<<f;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $n
	    Token::Operator           =
	    Token::Number             1
	    Token::Operator           <<
	    Token::Word               f
	    Token::Structure          ;
};

# the left shift, not a here-doc
test_statement '$num |= (1<<index($D_flags, $_)) for split //, $on;', q{
	Token::Symbol                      $num
	Token::Operator                        |=
	Structure::List
	    Token::Structure                   (
	    Statement::Expression
	        Token::Number                      1
	        Token::Operator                    <<
	        Token::Word                        index
	        Structure::List
	            Token::Structure                   (
	            Statement::Expression
	                Token::Symbol                      $D_flags
	                Token::Operator                    ,
	                Token::Magic                       $_
	            Token::Structure                   )
	    Token::Structure                   )
	Token::Word                            for
	Token::Word                            split
	Token::Regexp::Match                   //
	Token::Operator                        ,
	Token::Symbol                          $on
	Token::Structure                       ;
};

# the left shift, not a here-doc
test_statement 'my $n = $a[0]<<f();', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $n
	    Token::Operator                    =
	    Token::Symbol                      $a
	    Structure::Subscript
	        Token::Structure               [
	        Statement::Expression
	            Token::Number                  0
	        Token::Structure               ]
	    Token::Operator                    <<
	    Token::Word                        f
	    Structure::List
	        Token::Structure               (
	        Token::Structure               )
	    Token::Structure                   ;
};

# the left shift, not a here-doc
test_statement 'my $n = $h{a}<<f();', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $n
	    Token::Operator                    =
	    Token::Symbol                      $h
	    Structure::Subscript
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	        Token::Structure               }
	    Token::Operator                    <<
	    Token::Word                        f
	    Structure::List
	        Token::Structure               (
	        Token::Structure               )
	    Token::Structure                   ;
};

# the left shift, not a here-doc
test_statement 'my $n = f()<<g();', q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 $n
	    Token::Operator               =
	    Token::Word                   f
	    Structure::List
	        Token::Structure          (
	        Token::Structure          )
	    Token::Operator               <<
	    Token::Word                   g
	    Structure::List
	        Token::Structure          (
	        Token::Structure          )
	    Token::Structure              ;
};

# the left shift, not a here-doc
test_statement 'my $n = $i++<<f();', q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 $n
	    Token::Operator               =
	    Token::Symbol                 $i
	    Token::Operator               ++
	    Token::Operator               <<
	    Token::Word                   f
	    Structure::List
	        Token::Structure          (
	        Token::Structure          )
	    Token::Structure              ;
};

# the left shift, not a here-doc
test_statement 'my $n = $o->m<<f();', q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 $n
	    Token::Operator               =
	    Token::Symbol                 $o
	    Token::Operator               ->
	    Token::Word                   m
	    Token::Operator               <<
	    Token::Word                   f
	    Structure::List
	        Token::Structure          (
	        Token::Structure          )
	    Token::Structure              ;
};

# the left shift, not a here-doc
test_statement 'my $n = "1"<<f();', q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 $n
	    Token::Operator               =
	    Token::Quote::Double          "1"
	    Token::Operator               <<
	    Token::Word                   f
	    Structure::List
	        Token::Structure          (
	        Token::Structure          )
	    Token::Structure              ;
};

# the left shift, not a here-doc
test_statement 'my $n = time<<f();', q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 $n
	    Token::Operator               =
	    Token::Word                   time
	    Token::Operator               <<
	    Token::Word                   f
	    Structure::List
	        Token::Structure          (
	        Token::Structure          )
	    Token::Structure              ;
};

# the left shift, not a here-doc
test_statement 'print $fh<<EOT;', q{
	Token::Word       print
	Token::Symbol         $fh
	Token::Operator       <<
	Token::Word           EOT
	Token::Structure      ;
};

# A quoted terminator after a term is a shift by a string for perl; PPI
# keeps the here-doc there (no real program writes it, and the fuzzed
# fixtures 45 and 47 of t/data/08_regression test the here-doc scanner
# on that shape).
TODO: {
	local $TODO = 'PCL §69: << after a term is lexed as a here-doc when a word'
	  . ' or a quote follows';

	# the left shift, not a here-doc
	test_statement 'my $n = 1 << "EOT";', q{
		Statement::Variable
		    Token::Word               my
		    Token::Symbol                 $n
		    Token::Operator               =
		    Token::Number                 1
		    Token::Operator               <<
		    Token::Quote::Double          "EOT"
		    Token::Structure              ;
	};
}

# a here-doc (control)
test_document q{
	print <<EOT;
	x
	EOT
}, q{
	Statement
	    Token::Word           print
	    Token::HereDoc            <<EOT
	    Token::Structure          ;
};

# a here-doc (control)
test_document q{
	print <<"EOT";
	x
	EOT
}, q{
	Statement
	    Token::Word           print
	    Token::HereDoc            <<"EOT"
	    Token::Structure          ;
};

# a here-doc (control)
test_document q{
	print <<~EOT;
	  x
	  EOT
}, q{
	Statement
	    Token::Word           print
	    Token::HereDoc            <<~EOT
	    Token::Structure          ;
};

# a here-doc (control)
test_document q{
	push @a, <<EOT;
	x
	EOT
}, q{
	Statement
	    Token::Word           push
	    Token::Symbol             @a
	    Token::Operator           ,
	    Token::HereDoc            <<EOT
	    Token::Structure          ;
};

# a here-doc (control)
test_document q{
	my $x = <<EOT . "tail";
	x
	EOT
}, q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 $x
	    Token::Operator               =
	    Token::HereDoc                <<EOT
	    Token::Operator               .
	    Token::Quote::Double          "tail"
	    Token::Structure              ;
};

# a here-doc (control)
test_document q{
	print $fh <<EOT;
	x
	EOT
}, q{
	Statement
	    Token::Word           print
	    Token::Symbol             $fh
	    Token::HereDoc            <<EOT
	    Token::Structure          ;
};

# a here-doc (control)
test_document q{
	print STDOUT <<EOT;
	x
	EOT
}, q{
	Statement
	    Token::Word           print
	    Token::Word               STDOUT
	    Token::HereDoc            <<EOT
	    Token::Structure          ;
};

# a here-doc (control)
test_document q{
	return <<EOT;
	x
	EOT
}, q{
	Statement::Break
	    Token::Word           return
	    Token::HereDoc            <<EOT
	    Token::Structure          ;
};

# a here-doc (control)
test_document q{
	my @s = sort <<EOT;
	x
	EOT
}, q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             @s
	    Token::Operator           =
	    Token::Word               sort
	    Token::HereDoc            <<EOT
	    Token::Structure          ;
};

# a here-doc (control)
test_document q{
	my $s = "a" . <<EOT;
	x
	EOT
}, q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 $s
	    Token::Operator               =
	    Token::Quote::Double          "a"
	    Token::Operator               .
	    Token::HereDoc                <<EOT
	    Token::Structure              ;
};

# f(<<A, <<B): two here-docs (control)
test_document q{
	f(<<A, <<B);
	a
	A
	b
	B
}, q{
	Statement
	    Token::Word                    f
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::HereDoc                 <<A
	            Token::Operator                ,
	            Token::HereDoc                 <<B
	        Token::Structure               )
	    Token::Structure                   ;
};

# no here-doc (control)
test_statement 'my $n = 1<<2;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $n
	    Token::Operator           =
	    Token::Number             1
	    Token::Operator           <<
	    Token::Number             2
	    Token::Structure          ;
};

# no here-doc (control)
test_statement '$x <<= 2;', q{
	Token::Symbol     $x
	Token::Operator       <<=
	Token::Number         2
	Token::Structure      ;
};

# no here-doc (control)
test_statement 'my $n = $x << $y;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $n
	    Token::Operator           =
	    Token::Symbol             $x
	    Token::Operator           <<
	    Token::Symbol             $y
	    Token::Structure          ;
};

# §70 -- a { that starts a statement and is followed by ; is a BLOCK
# (perlref: `{;` is the disambiguator), and a bare block is a statement
# of its own: perl reads `{;} print 1;` as an empty block and then the
# print (toke.c yyl_leftcurly under XSTATE: the brace is a block unless
# its look-ahead finds a hash; the block's } ends the statement).  An
# EMPTY {} or { # comment } that starts a statement is an anonymous hash
# for perl itself (toke.c: a } right after the {, comments skipped, is
# HASHBRACK; `perl -e '{} print 1'` is a syntax error), so PPI's
# Constructor there is right (controls).
# the block ends its statement
test_document '{;} print 1;', q{
	Statement::Compound
	    Structure::Block
	        Token::Structure              {
	        Statement::Null
	            Token::Structure              ;
	        Token::Structure              }
	Statement
	    Token::Word                   print
	    Token::Number                     1
	    Token::Structure                  ;
};

# the block ends its statement
test_document '{ ; } print 1;', q{
	Statement::Compound
	    Structure::Block
	        Token::Structure              {
	        Statement::Null
	            Token::Structure              ;
	        Token::Structure              }
	Statement
	    Token::Word                   print
	    Token::Number                     1
	    Token::Structure                  ;
};

# the block ends its statement
test_document q{
	{;
	# c
	}
	print 1;
}, q{
	Statement::Compound
	    Structure::Block
	        Token::Structure              {
	        Statement::Null
	            Token::Structure              ;
	        Token::Structure              }
	Statement
	    Token::Word                   print
	    Token::Number                     1
	    Token::Structure                  ;
};

# the block ends its statement
test_document '{ ; my $x = 1; } print 1;', q{
	Statement::Compound
	    Structure::Block
	        Token::Structure              {
	        Statement::Null
	            Token::Structure              ;
	        Statement::Variable
	            Token::Word                   my
	            Token::Symbol                     $x
	            Token::Operator                   =
	            Token::Number                     1
	            Token::Structure                  ;
	        Token::Structure              }
	Statement
	    Token::Word                   print
	    Token::Number                     1
	    Token::Structure                  ;
};

# the block ends its statement
test_document '{; a => 1 } print 1;', q{
	Statement::Compound
	    Structure::Block
	        Token::Structure              {
	        Statement::Null
	            Token::Structure              ;
	        Statement
	            Token::Word                   a
	            Token::Operator                   =>
	            Token::Number                     1
	        Token::Structure              }
	Statement
	    Token::Word                   print
	    Token::Number                     1
	    Token::Structure                  ;
};

# the block ends its statement
test_document '{ ;; } f();', q{
	Statement::Compound
	    Structure::Block
	        Token::Structure              {
	        Statement::Null
	            Token::Structure              ;
	        Statement::Null
	            Token::Structure              ;
	        Token::Structure              }
	Statement
	    Token::Word                   f
	    Structure::List
	        Token::Structure              (
	        Token::Structure              )
	    Token::Structure                  ;
};

# the inner block ends its statement
test_statement 'sub f { {;} 1 }', q{
	Statement::Sub
	    Token::Word                           sub
	    Token::Word                               f
	    Structure::Block
	        Token::Structure                      {
	        Statement::Compound
	            Structure::Block
	                Token::Structure                      {
	                Statement::Null
	                    Token::Structure                      ;
	                Token::Structure                      }
	        Statement
	            Token::Number                         1
	        Token::Structure                      }
};

# as perl reads it (control)
test_document '{ 1 } print 1;', q{
	Statement::Compound
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	Statement
	    Token::Word                print
	    Token::Number                  1
	    Token::Structure               ;
};

# as perl reads it (control)
test_document 'L: {;} print 1;', q{
	Statement::Compound
	    Token::Label                  L:
	    Structure::Block
	        Token::Structure              {
	        Statement::Null
	            Token::Structure              ;
	        Token::Structure              }
	Statement
	    Token::Word                   print
	    Token::Number                     1
	    Token::Structure                  ;
};

# as perl reads it (control)
test_document 'do {;}; print 1;', q{
	Statement
	    Token::Word                   do
	    Structure::Block
	        Token::Structure              {
	        Statement::Null
	            Token::Structure              ;
	        Token::Structure              }
	    Token::Structure                  ;
	Statement
	    Token::Word                   print
	    Token::Number                     1
	    Token::Structure                  ;
};

# as perl reads it (control)
test_document '{ }; print 1;', q{
	Statement
	    Structure::Constructor
	        Token::Structure            {
	        Token::Structure            }
	    Token::Structure                ;
	Statement
	    Token::Word                 print
	    Token::Number                   1
	    Token::Structure                ;
};

# as perl reads it (control)
test_document '{ "a", 1 }; print 1;', q{
	Statement
	    Structure::Constructor
	        Token::Structure                  {
	        Statement
	            Token::Quote::Double              "a"
	            Token::Operator                   ,
	            Token::Number                     1
	        Token::Structure                  }
	    Token::Structure                      ;
	Statement
	    Token::Word                       print
	    Token::Number                         1
	    Token::Structure                      ;
};

# PPI::Structure::Constructor (control)
test_statement '{} print 1;', q{
	Structure::Constructor
	    Token::Structure        {
	    Token::Structure        }
	Token::Word                 print
	Token::Number               1
	Token::Structure            ;
};

# PPI::Structure::Constructor (control)
test_document q{
	{ # c
	} print 1;
}, q{
	Statement
	    Structure::Constructor
	        Token::Structure            {
	        Token::Structure            }
	    Token::Word                     print
	    Token::Number                   1
	    Token::Structure                ;
};

# PPI::Structure::Block (control)
test_statement 'my @l = map {; "$_" => 1 } @x;', q{
	Statement::Variable
	    Token::Word                       my
	    Token::Symbol                         @l
	    Token::Operator                       =
	    Token::Word                           map
	    Structure::Block
	        Token::Structure                  {
	        Statement::Null
	            Token::Structure                  ;
	        Statement
	            Token::Quote::Double              "$_"
	            Token::Operator                       =>
	            Token::Number                         1
	        Token::Structure                  }
	    Token::Symbol                         @x
	    Token::Structure                      ;
};

# PPI::Structure::Constructor (control)
test_statement 'my $h = {};', q{
	Statement::Variable
	    Token::Word                 my
	    Token::Symbol                   $h
	    Token::Operator                 =
	    Structure::Constructor
	        Token::Structure            {
	        Token::Structure            }
	    Token::Structure                ;
};

# §71 -- / after a BUILTIN that takes an operand starts a match (the builtin
# half of §11): perl expects a term after print, sin, length, join, when,
# while, until, for, ... (toke.c yyl_slash: scan_pat unless PL_expect is
# XOPERATOR), so `$_ = "x"; print /x/, "\n";` prints 1, and
# `sin / 25 ; # / ; die "x";` matches ` 25 ; # ` and then dies.  In the
# filehandle slot of print $fh /x/ (whitespace before the /, none after)
# the / starts the list too.  After a method name the / divides, also
# when the method is called split or map.
# the match /x/
test_statement 'print /x/, 1;', q{
	Token::Word           print
	Token::Regexp::Match      /x/
	Token::Operator           ,
	Token::Number             1
	Token::Structure          ;
};

# the match /x/
test_statement 'print/x/;', q{
	Token::Word           print
	Token::Regexp::Match      /x/
	Token::Structure          ;
};

# the match /x/
test_statement 'print "m" when /x/;', q{
	Token::Word           print
	Token::Quote::Double      "m"
	Token::Word               when
	Token::Regexp::Match      /x/
	Token::Structure          ;
};

# the match /x/g
test_statement '$n++ while /x/g;', q{
	Token::Symbol         $n
	Token::Operator           ++
	Token::Word               while
	Token::Regexp::Match      /x/g
	Token::Structure          ;
};

# the match /x/
test_statement '$n++ until /x/;', q{
	Token::Symbol         $n
	Token::Operator           ++
	Token::Word               until
	Token::Regexp::Match      /x/
	Token::Structure          ;
};

# the match /(\w)/g
test_statement 'push @r, $_ for /(\w)/g;', q{
	Token::Word           push
	Token::Symbol             @r
	Token::Operator           ,
	Token::Magic              $_
	Token::Word               for
	Token::Regexp::Match      /(\w)/g
	Token::Structure          ;
};

# the match /;/
test_statement 'my @r = (sin /;/, 9);', q{
	Statement::Variable
	    Token::Word                       my
	    Token::Symbol                         @r
	    Token::Operator                       =
	    Structure::List
	        Token::Structure                  (
	        Statement::Expression
	            Token::Word                       sin
	            Token::Regexp::Match              /;/
	            Token::Operator                   ,
	            Token::Number                     9
	        Token::Structure                  )
	    Token::Structure                      ;
};

# the match / 25 ; # /
test_document 'sin / 25 ; # / ; die "x";', q{
	Statement
	    Token::Word               sin
	    Token::Regexp::Match          / 25 ; # /
	    Token::Structure              ;
	Statement
	    Token::Word               die
	    Token::Quote::Double          "x"
	    Token::Structure              ;
};

# the match /b/
test_statement 'my $n = length /b/;', q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 $n
	    Token::Operator               =
	    Token::Word                   length
	    Token::Regexp::Match          /b/
	    Token::Structure              ;
};

# the match /A/i
test_statement 'print lc /A/i;', q{
	Token::Word           print
	Token::Word               lc
	Token::Regexp::Match      /A/i
	Token::Structure          ;
};

# the match /,/
test_statement 'print join /,/, @a;', q{
	Token::Word           print
	Token::Word               join
	Token::Regexp::Match      /,/
	Token::Operator           ,
	Token::Symbol             @a
	Token::Structure          ;
};

# the match /=/
test_statement 'print /=/ ? 1 : 0;', q{
	Token::Word           print
	Token::Regexp::Match      /=/
	Token::Operator           ?
	Token::Number             1
	Token::Operator           :
	Token::Number             0
	Token::Structure          ;
};

# the match //
test_statement 'print // ? 1 : 0;', q{
	Token::Word           print
	Token::Regexp::Match      //
	Token::Operator           ?
	Token::Number             1
	Token::Operator           :
	Token::Number             0
	Token::Structure          ;
};

# the match /x/
test_statement 'print CORE::print /x/;', q{
	Token::Word           print
	Token::Word               CORE::print
	Token::Regexp::Match      /x/
	Token::Structure          ;
};

# the match /x/
test_statement 'print $fh /x/, 1;', q{
	Token::Word           print
	Token::Symbol             $fh
	Token::Regexp::Match      /x/
	Token::Operator           ,
	Token::Number             1
	Token::Structure          ;
};

# sin / 25 ; # / ; die: the ; and the # are pattern text
test_document q{
	sin / 25 ; # / ; die "x";
	print 1;
}, q{
	Statement
	    Token::Word               sin
	    Token::Regexp::Match          / 25 ; # /
	    Token::Structure              ;
	Statement
	    Token::Word               die
	    Token::Quote::Double          "x"
	    Token::Structure              ;
	Statement
	    Token::Word               print
	    Token::Number                 1
	    Token::Structure              ;
};

# a method's value divided
test_statement 'my $n = P->new->split / 3;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $n
	    Token::Operator           =
	    Token::Word               P
	    Token::Operator           ->
	    Token::Word               new
	    Token::Operator           ->
	    Token::Word               split
	    Token::Operator           /
	    Token::Number             3
	    Token::Structure          ;
};

# a method's value divided
test_statement 'my $n = $o->map / 2;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $n
	    Token::Operator           =
	    Token::Symbol             $o
	    Token::Operator           ->
	    Token::Word               map
	    Token::Operator           /
	    Token::Number             2
	    Token::Structure          ;
};

# The controls: a / after a builtin that takes no operand, after a method
# name, a variable, a subscript or print $fh with a space after the / is a
# division; a // after a builtin whose operand may be left out (shift, pop,
# undef, pos: toke.c UNIDOR, XTERMORDORDOR) is the defined-or; split, grep,
# map, return and the if / unless modifiers were right; after a word spelled
# like an operator -- x, a user's sub, here a constant -- the / divides.
# Operator=/ (control)
test_statement 'my $t = time / 2;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $t
	    Token::Operator           =
	    Token::Word               time
	    Token::Operator           /
	    Token::Number             2
	    Token::Structure          ;
};

# Operator=/ (control)
test_statement 'my $n = wantarray / 2;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $n
	    Token::Operator           =
	    Token::Word               wantarray
	    Token::Operator           /
	    Token::Number             2
	    Token::Structure          ;
};

# Operator=/ (control)
test_statement 'my $n = $o->print / 2;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $n
	    Token::Operator           =
	    Token::Symbol             $o
	    Token::Operator           ->
	    Token::Word               print
	    Token::Operator           /
	    Token::Number             2
	    Token::Structure          ;
};

# Operator=/ (control)
test_statement 'my $n = $h{a} / 2;', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $n
	    Token::Operator                    =
	    Token::Symbol                      $h
	    Structure::Subscript
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	        Token::Structure               }
	    Token::Operator                    /
	    Token::Number                      2
	    Token::Structure                   ;
};

# Operator=/ (control)
test_statement 'print $fh / 2;', q{
	Token::Word       print
	Token::Symbol         $fh
	Token::Operator       /
	Token::Number         2
	Token::Structure      ;
};

# Operator=/= (control)
test_statement '$x /= 2;', q{
	Token::Symbol     $x
	Token::Operator       /=
	Token::Number         2
	Token::Structure      ;
};

# Operator=// (control)
test_statement 'my $x = shift // 7;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $x
	    Token::Operator           =
	    Token::Word               shift
	    Token::Operator           //
	    Token::Number             7
	    Token::Structure          ;
};

# Operator=// (control)
test_statement 'my $x = pop // 5;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $x
	    Token::Operator           =
	    Token::Word               pop
	    Token::Operator           //
	    Token::Number             5
	    Token::Structure          ;
};

# Operator=// (control)
test_statement 'my $x = undef // 1;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $x
	    Token::Operator           =
	    Token::Word               undef
	    Token::Operator           //
	    Token::Number             1
	    Token::Structure          ;
};

# Operator=// (control)
test_statement 'my $p = pos // 0;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $p
	    Token::Operator           =
	    Token::Word               pos
	    Token::Operator           //
	    Token::Number             0
	    Token::Structure          ;
};

# Operator=// (control)
test_statement 'my $x = CORE::shift // 2;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $x
	    Token::Operator           =
	    Token::Word               CORE::shift
	    Token::Operator           //
	    Token::Number             2
	    Token::Structure          ;
};

# Regexp::Match=// (control)
test_statement 'my @c = split //, $s;', q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 @c
	    Token::Operator               =
	    Token::Word                   split
	    Token::Regexp::Match          //
	    Token::Operator               ,
	    Token::Symbol                 $s
	    Token::Structure              ;
};

# Regexp::Match=/,/ (control)
test_statement 'my @c = split /,/, $s;', q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 @c
	    Token::Operator               =
	    Token::Word                   split
	    Token::Regexp::Match          /,/
	    Token::Operator               ,
	    Token::Symbol                 $s
	    Token::Structure              ;
};

# Regexp::Match=/x/ (control)
test_statement 'my @g = grep /x/, @a;', q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 @g
	    Token::Operator               =
	    Token::Word                   grep
	    Token::Regexp::Match          /x/
	    Token::Operator               ,
	    Token::Symbol                 @a
	    Token::Structure              ;
};

# Regexp::Match=/(x)/ (control)
test_statement 'my @m = map /(x)/, @a;', q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 @m
	    Token::Operator               =
	    Token::Word                   map
	    Token::Regexp::Match          /(x)/
	    Token::Operator               ,
	    Token::Symbol                 @a
	    Token::Structure              ;
};

# Regexp::Match=/x/ (control)
test_statement 'return /x/;', q{
	Statement::Break
	    Token::Word               return
	    Token::Regexp::Match          /x/
	    Token::Structure              ;
};

# Regexp::Match=/x/ (control)
test_statement 'print 1 if /x/;', q{
	Token::Word           print
	Token::Number             1
	Token::Word               if
	Token::Regexp::Match      /x/
	Token::Structure          ;
};

# Regexp::Match=/x/ (control)
test_statement 'print 1 unless /x/;', q{
	Token::Word           print
	Token::Number             1
	Token::Word               unless
	Token::Regexp::Match      /x/
	Token::Structure          ;
};

# Operator=/ (control)
test_statement 'my $n = 2 * x / 2;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $n
	    Token::Operator           =
	    Token::Number             2
	    Token::Operator           *
	    Token::Word               x
	    Token::Operator           /
	    Token::Number             2
	    Token::Structure          ;
};

# §72 -- % and a digit run where perl expects a term names a HASH: perl
# reads %12 as the hash named 12 as it reads @12 as the array (toke.c:
# under XTERM a % starts scan_ident, and a digit run is an identifier), so
# `no strict; %12 = (a => 1); print keys %12;` prints a.  After a term, and
# after a word that may be a user's constant, it is the modulus.  A cast
# takes a term too: \%12 is a reference to that hash, \*1 to the glob *1,
# \<STDIN> to a readline's value.  The name ends at its last digit (%12x 2
# is %12 x 2), as perl's scan_ident reads a digit run.
# Symbol=%12
test_statement '%12 = (a => 1);', q{
	Token::Symbol              %12
	Token::Operator                =
	Structure::List
	    Token::Structure           (
	    Statement::Expression
	        Token::Word                a
	        Token::Operator            =>
	        Token::Number              1
	    Token::Structure           )
	Token::Structure               ;
};

# Symbol=%12
test_statement 'print keys %12;', q{
	Token::Word       print
	Token::Word           keys
	Token::Symbol         %12
	Token::Structure      ;
};

# Symbol=%12
test_statement 'print %12;', q{
	Token::Word       print
	Token::Symbol         %12
	Token::Structure      ;
};

# Symbol=%12
test_statement 'my $n = %12 ? 1 : 0;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $n
	    Token::Operator           =
	    Token::Symbol             %12
	    Token::Operator           ?
	    Token::Number             1
	    Token::Operator           :
	    Token::Number             0
	    Token::Structure          ;
};

# Symbol=%12
test_statement 'my @l = (%12);', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      @l
	    Token::Operator                    =
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Symbol                  %12
	        Token::Structure               )
	    Token::Structure                   ;
};

# Symbol=%12
test_statement 'my $n = scalar(%12);', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $n
	    Token::Operator                    =
	    Token::Word                        scalar
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Symbol                  %12
	        Token::Structure               )
	    Token::Structure                   ;
};

# Symbol=%12
test_statement 'f(%12);', q{
	Token::Word                f
	Structure::List
	    Token::Structure           (
	    Statement::Expression
	        Token::Symbol              %12
	    Token::Structure           )
	Token::Structure               ;
};

# Symbol=%12
test_statement 'my $r = \%12;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $r
	    Token::Operator           =
	    Token::Cast               \
	    Token::Symbol             %12
	    Token::Structure          ;
};

# Symbol=%0
test_statement '%0 = ();', q{
	Token::Symbol         %0
	Token::Operator           =
	Structure::List
	    Token::Structure      (
	    Token::Structure      )
	Token::Structure          ;
};

# Symbol=*1
test_statement 'my $r = \*1;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $r
	    Token::Operator           =
	    Token::Cast               \
	    Token::Symbol             *1
	    Token::Structure          ;
};

# QuoteLike::Readline=<STDIN>
test_statement 'my $r = \<STDIN>;', q{
	Statement::Variable
	    Token::Word                     my
	    Token::Symbol                       $r
	    Token::Operator                     =
	    Token::Cast                         \
	    Token::QuoteLike::Readline          <STDIN>
	    Token::Structure                    ;
};

# Symbol=%12
test_statement 'my @l = (%12x 2);', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      @l
	    Token::Operator                    =
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Symbol                  %12
	            Token::Operator                x
	            Token::Number                  2
	        Token::Structure               )
	    Token::Structure                   ;
};

# The controls: after a term (a number, a variable, a subscript, a postfix
# ++), after a builtin that takes no operand and after a user's word -- a
# constant for all PPI knows -- % before a digit is the modulus, also in
# print $fh %12 (perl: a digit cannot start the list's first term there);
# @12 and $#a were right; %{12} is a cast.
# Operator=% (control)
test_statement 'my $n = 7%12;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $n
	    Token::Operator           =
	    Token::Number             7
	    Token::Operator           %
	    Token::Number             12
	    Token::Structure          ;
};

# Operator=% (control)
test_statement 'my $n = $x %12;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $n
	    Token::Operator           =
	    Token::Symbol             $x
	    Token::Operator           %
	    Token::Number             12
	    Token::Structure          ;
};

# Operator=% (control)
test_statement 'my $n = $x % 12;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $n
	    Token::Operator           =
	    Token::Symbol             $x
	    Token::Operator           %
	    Token::Number             12
	    Token::Structure          ;
};

# Operator=% (control)
test_statement 'my $n = $h{a}%12;', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $n
	    Token::Operator                    =
	    Token::Symbol                      $h
	    Structure::Subscript
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	        Token::Structure               }
	    Token::Operator                    %
	    Token::Number                      12
	    Token::Structure                   ;
};

# Operator=% (control)
test_statement 'my $n = $i++%12;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $n
	    Token::Operator           =
	    Token::Symbol             $i
	    Token::Operator           ++
	    Token::Operator           %
	    Token::Number             12
	    Token::Structure          ;
};

# Operator=% (control)
test_statement 'my $n = time %12;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $n
	    Token::Operator           =
	    Token::Word               time
	    Token::Operator           %
	    Token::Number             12
	    Token::Structure          ;
};

# Operator=% (control)
test_statement 'my $n = K %12;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $n
	    Token::Operator           =
	    Token::Word               K
	    Token::Operator           %
	    Token::Number             12
	    Token::Structure          ;
};

# Operator=% (control)
test_statement 'print $fh %12;', q{
	Token::Word       print
	Token::Symbol         $fh
	Token::Operator       %
	Token::Number         12
	Token::Structure      ;
};

# Magic=@12 (control)
test_statement 'my @a = @12;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             @a
	    Token::Operator           =
	    Token::Magic              @12
	    Token::Structure          ;
};

# ArrayIndex=$#a (control)
test_statement 'my $n = $#a;', q{
	Statement::Variable
	    Token::Word            my
	    Token::Symbol              $n
	    Token::Operator            =
	    Token::ArrayIndex          $#a
	    Token::Structure           ;
};

# Cast=% (control)
test_statement 'my %h = %{12};', q{
	Statement::Variable
	    Token::Word                my
	    Token::Symbol                  %h
	    Token::Operator                =
	    Token::Cast                    %
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              12
	        Token::Structure           }
	    Token::Structure               ;
};

# Symbol=%h (control)
test_statement 'my $r = \%h;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $r
	    Token::Operator           =
	    Token::Cast               \
	    Token::Symbol             %h
	    Token::Structure          ;
};

# §73 -- a lone _ is a WORD where perl reads a name: before a ( it calls
# the sub named _ (`sub _ { "x" } print _(), "y\n";` prints xy -- the
# gettext idiom), before a fat comma it is the string "_", after -> it is
# a method's name, in a hash subscript {_} the key "_", and after sort the
# comparison sub's.  It is the stat filehandle as the operand of a
# filetest, stat and lstat (toke.c reads _ as a plain word; op.c's ck_ftst
# gives the bareword _ its meaning there); elsewhere a bareword _ is the
# string "_" (`my $v = _;`), or a call when a sub _ is declared.
# _ is a word
test_document 'sub _ { "x" } print _(), "y";', q{
	Statement::Sub
	    Token::Word                       sub
	    Token::Word                           _
	    Structure::Block
	        Token::Structure                  {
	        Statement
	            Token::Quote::Double              "x"
	        Token::Structure                  }
	Statement
	    Token::Word                       print
	    Token::Word                           _
	    Structure::List
	        Token::Structure                  (
	        Token::Structure                  )
	    Token::Operator                       ,
	    Token::Quote::Double                  "y"
	    Token::Structure                      ;
};

# _ is a word
test_statement 'print _("text");', q{
	Token::Word                   print
	Token::Word                       _
	Structure::List
	    Token::Structure              (
	    Statement::Expression
	        Token::Quote::Double          "text"
	    Token::Structure              )
	Token::Structure                  ;
};

# _ is a word
test_statement 'print _ ("text");', q{
	Token::Word                   print
	Token::Word                       _
	Structure::List
	    Token::Structure              (
	    Statement::Expression
	        Token::Quote::Double          "text"
	    Token::Structure              )
	Token::Structure                  ;
};

# _ is a word
test_statement 'my %h = (_ => 1);', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      %h
	    Token::Operator                    =
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Word                    _
	            Token::Operator                =>
	            Token::Number                  1
	        Token::Structure               )
	    Token::Structure                   ;
};

# _ is a word
test_statement 'my $v = __PACKAGE__->_();', q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 $v
	    Token::Operator               =
	    Token::Word                   __PACKAGE__
	    Token::Operator               ->
	    Token::Word                   _
	    Structure::List
	        Token::Structure          (
	        Token::Structure          )
	    Token::Structure              ;
};

# _ is a word
test_statement 'my $v = $o->_;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $v
	    Token::Operator           =
	    Token::Symbol             $o
	    Token::Operator           ->
	    Token::Word               _
	    Token::Structure          ;
};

# _ is a word
test_statement 'my @l = sort _ @x;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             @l
	    Token::Operator           =
	    Token::Word               sort
	    Token::Word               _
	    Token::Symbol             @x
	    Token::Structure          ;
};

# _ is a word
test_statement 'my $v = $h{_};', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $v
	    Token::Operator                    =
	    Token::Symbol                      $h
	    Structure::Subscript
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    _
	        Token::Structure               }
	    Token::Structure                   ;
};

# _ is a word
test_statement 'my @v = @h{_, "a"};', q{
	Statement::Variable
	    Token::Word                       my
	    Token::Symbol                         @v
	    Token::Operator                       =
	    Token::Symbol                         @h
	    Structure::Subscript
	        Token::Structure                  {
	        Statement::Expression
	            Token::Word                       _
	            Token::Operator                   ,
	            Token::Quote::Double              "a"
	        Token::Structure                  }
	    Token::Structure                      ;
};

# _ is a word
test_statement 'my $v = _;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $v
	    Token::Operator           =
	    Token::Word               _
	    Token::Structure          ;
};

# The controls: the stat filehandle after a filetest, stacked filetests,
# stat and lstat, with and without parens; sub _ names the sub; &_ is the
# code symbol.
# Magic=_ (control)
test_statement 'print -e _ ? 1 : 0;', q{
	Token::Word       print
	Token::Operator       -e
	Token::Magic          _
	Token::Operator       ?
	Token::Number         1
	Token::Operator       :
	Token::Number         0
	Token::Structure      ;
};

# Magic=_ (control)
test_statement 'print 1 if -e _ && 1;', q{
	Token::Word       print
	Token::Number         1
	Token::Word           if
	Token::Operator       -e
	Token::Magic          _
	Token::Operator       &&
	Token::Number         1
	Token::Structure      ;
};

# Magic=_ (control)
test_statement 'my @s = stat _;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             @s
	    Token::Operator           =
	    Token::Word               stat
	    Token::Magic              _
	    Token::Structure          ;
};

# Magic=_ (control)
test_statement 'my @s = lstat(_);', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      @s
	    Token::Operator                    =
	    Token::Word                        lstat
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Magic                   _
	        Token::Structure               )
	    Token::Structure                   ;
};

# Magic=_ (control)
test_statement 'my $n = (stat _)[7];', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $n
	    Token::Operator                    =
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Word                    stat
	            Token::Magic                   _
	        Token::Structure               )
	    Structure::Subscript
	        Token::Structure               [
	        Statement::Expression
	            Token::Number                  7
	        Token::Structure               ]
	    Token::Structure                   ;
};

# Magic=_ (control)
test_statement 'my $n = -s _ / 2;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $n
	    Token::Operator           =
	    Token::Operator           -s
	    Token::Magic              _
	    Token::Operator           /
	    Token::Number             2
	    Token::Structure          ;
};

# Magic=_ (control)
test_statement 'print 1 if -f -w _;', q{
	Token::Word       print
	Token::Number         1
	Token::Word           if
	Token::Operator       -f
	Token::Operator       -w
	Token::Magic          _
	Token::Structure      ;
};

# Word=_ (control)
test_statement 'sub _ { 1 }', q{
	Statement::Sub
	    Token::Word                sub
	    Token::Word                    _
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
};

# Symbol=&_ (control)
test_statement 'print &_();', q{
	Token::Word           print
	Token::Symbol             &_
	Structure::List
	    Token::Structure      (
	    Token::Structure      )
	Token::Structure          ;
};

# §74 -- %^ where perl expects a term is ONE token: the punctuation hash %^
# (the hash of $^), as %- and %+ are, or -- when a caret name's character
# follows -- the hash of that caret variable, %^H and %^W as $^H and $^W:
# `no strict; %^ = (a => 1); print keys %^;` prints a, and
# `no strict; %^W = (w => 1); print keys %^W;` prints w.
# Magic=%^
test_statement 'my $n = %^ ? 1 : 0;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $n
	    Token::Operator           =
	    Token::Magic              %^
	    Token::Operator           ?
	    Token::Number             1
	    Token::Operator           :
	    Token::Number             0
	    Token::Structure          ;
};

# Magic=%^
test_statement 'print %^;', q{
	Token::Word       print
	Token::Magic          %^
	Token::Structure      ;
};

# Magic=%^
test_statement 'my @k = keys %^;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             @k
	    Token::Operator           =
	    Token::Word               keys
	    Token::Magic              %^
	    Token::Structure          ;
};

# Magic=%^
test_statement '%^ = (a => 1);', q{
	Token::Magic               %^
	Token::Operator                =
	Structure::List
	    Token::Structure           (
	    Statement::Expression
	        Token::Word                a
	        Token::Operator            =>
	        Token::Number              1
	    Token::Structure           )
	Token::Structure               ;
};

# Magic=%^
test_statement 'my $r = \%^;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $r
	    Token::Operator           =
	    Token::Cast               \
	    Token::Magic              %^
	    Token::Structure          ;
};

# Magic=%^
test_statement 'my @l = (%^);', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      @l
	    Token::Operator                    =
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Magic                   %^
	        Token::Structure               )
	    Token::Structure                   ;
};

# Magic=%^W
test_statement 'print %^W;', q{
	Token::Word       print
	Token::Magic          %^W
	Token::Structure      ;
};

# The controls: %^H was right; $^W and $^ are scalars; after a term the %
# is the modulus.
# Magic=%^H (control)
test_statement 'my %x = %^H;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             %x
	    Token::Operator           =
	    Token::Magic              %^H
	    Token::Structure          ;
};

# Magic=%^H (control)
test_statement '%^H = ();', q{
	Token::Magic          %^H
	Token::Operator           =
	Structure::List
	    Token::Structure      (
	    Token::Structure      )
	Token::Structure          ;
};

# Magic=$^W (control)
test_statement 'my $w = $^W;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $w
	    Token::Operator           =
	    Token::Magic              $^W
	    Token::Structure          ;
};

# Magic=$^ (control)
test_statement 'my $t = $^;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $t
	    Token::Operator           =
	    Token::Magic              $^
	    Token::Structure          ;
};

# Operator=% (control)
test_statement 'my $n = $x %2;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $n
	    Token::Operator           =
	    Token::Symbol             $x
	    Token::Operator           %
	    Token::Number             2
	    Token::Structure          ;
};

# §75 -- a digit-named array ends at its last digit: perl's scan_ident reads
# a digit run as the whole name, so `@1x 2` is the array @1, the repetition
# operator and 2 (`no strict; @1 = (5); print @1x 2;` prints 11), and
# `@12x3` is @12 x 3 -- the array twin of §72's %12x.  PPI reads the word
# characters after the digits into one Magic token, @1x.
# Magic=@1
test_statement 'print @1x 2;', q{
	Token::Word       print
	Token::Magic          @1
	Token::Operator       x
	Token::Number         2
	Token::Structure      ;
};

# Magic=@12
test_statement 'print @12x3;', q{
	Token::Word       print
	Token::Magic          @12
	Token::Operator       x
	Token::Number         3
	Token::Structure      ;
};

# Magic=@1
test_statement 'my $c = @1x2;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $c
	    Token::Operator           =
	    Token::Magic              @1
	    Token::Operator           x
	    Token::Number             2
	    Token::Structure          ;
};

# Magic=@0
test_statement 'my @l = (@0x 2);', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      @l
	    Token::Operator                    =
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Magic                   @0
	            Token::Operator                x
	            Token::Number                  2
	        Token::Structure               )
	    Token::Structure                   ;
};

# The controls: a spaced x, a name that starts with a letter or _, a long
# digit run, a braced name, a capture variable and a digit run before a dot
# were right.
# Magic=@1 (control)
test_statement 'print @1 x 2;', q{
	Token::Word       print
	Token::Magic          @1
	Token::Operator       x
	Token::Number         2
	Token::Structure      ;
};

# Symbol=@a1x (control)
test_statement 'print @a1x;', q{
	Token::Word       print
	Token::Symbol         @a1x
	Token::Structure      ;
};

# Symbol=@_x (control)
test_statement 'print @_x;', q{
	Token::Word       print
	Token::Symbol         @_x
	Token::Structure      ;
};

# Magic=@119797 (control)
test_statement 'print @119797;', q{
	Token::Word       print
	Token::Magic          @119797
	Token::Structure      ;
};

# Operator=x (control)
test_statement 'print @{1}x 2;', q{
	Token::Word            print
	Token::Cast                @
	Structure::Block
	    Token::Structure       {
	    Statement
	        Token::Number          1
	    Token::Structure       }
	Token::Operator            x
	Token::Number              2
	Token::Structure           ;
};

# Magic=$1 (control)
test_statement 'print $1x 2;', q{
	Token::Word       print
	Token::Magic          $1
	Token::Operator       x
	Token::Number         2
	Token::Structure      ;
};

# Magic=@1 (control)
test_statement 'print @1.5;', q{
	Token::Word       print
	Token::Magic          @1
	Token::Operator       .
	Token::Number         5
	Token::Structure      ;
};

# Magic=@12 (control)
test_statement 'my @l = @12[0, 1];', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      @l
	    Token::Operator                    =
	    Token::Magic                       @12
	    Structure::Subscript
	        Token::Structure               [
	        Statement::Expression
	            Token::Number                  0
	            Token::Operator                ,
	            Token::Number                  1
	        Token::Structure               ]
	    Token::Structure                   ;
};

# §76 -- after the module name of a use or no statement, and after its
# version, perl expects a term, the import list (toke.c S_tokenize_use sets
# PL_expect = XTERM), so a <...> there is a glob: `use List::Util <max
# sum>;` imports max and sum, as qw<max sum> does.  PPI reads the < as a
# less-than after a word it cannot know.
# QuoteLike::Readline=<a b>
test_statement 'use Mod <a b>;', q{
	Statement::Include
	    Token::Word                     use
	    Token::Word                         Mod
	    Token::QuoteLike::Readline          <a b>
	    Token::Structure                    ;
};

# QuoteLike::Readline=<a b>
test_statement 'use Mod<a b>;', q{
	Statement::Include
	    Token::Word                     use
	    Token::Word                         Mod
	    Token::QuoteLike::Readline          <a b>
	    Token::Structure                    ;
};

# QuoteLike::Readline=<a b>
test_statement 'no Mod <a b>;', q{
	Statement::Include
	    Token::Word                     no
	    Token::Word                         Mod
	    Token::QuoteLike::Readline          <a b>
	    Token::Structure                    ;
};

# QuoteLike::Readline=<a b>
test_statement 'use Mod::Sub <a b>;', q{
	Statement::Include
	    Token::Word                     use
	    Token::Word                         Mod::Sub
	    Token::QuoteLike::Readline          <a b>
	    Token::Structure                    ;
};

# QuoteLike::Readline=<a b>
test_statement 'use Mod 1.2 <a b>;', q{
	Statement::Include
	    Token::Word                     use
	    Token::Word                         Mod
	    Token::Number::Float                1.2
	    Token::QuoteLike::Readline          <a b>
	    Token::Structure                    ;
};

# QuoteLike::Readline=<./x ./y>
test_statement 'use lib <./x ./y>;', q{
	Statement::Include
	    Token::Word                     use
	    Token::Word                         lib
	    Token::QuoteLike::Readline          <./x ./y>
	    Token::Structure                    ;
};

# QuoteLike::Readline=<a b>
test_document 'L: use Mod <a b>;', q{
	Statement::Compound
	    Token::Label                    L:
	Statement::Include
	    Token::Word                     use
	    Token::Word                         Mod
	    Token::QuoteLike::Readline          <a b>
	    Token::Structure                    ;
};

# The controls: a version alone, the statement after the use, a qw() list
# and a list in parentheses were right, and the feature list written as a
# glob gives no warning; its tree is a TODO row like those above.
# Operator=< (control)
test_document 'use Mod; $x < $y;', q{
	Statement::Include
	    Token::Word           use
	    Token::Word               Mod
	    Token::Structure          ;
	Statement
	    Token::Symbol         $x
	    Token::Operator           <
	    Token::Symbol             $y
	    Token::Structure          ;
};

# Operator=< (control)
test_document 'use 5.010; 1 < 2;', q{
	Statement::Include
	    Token::Word               use
	    Token::Number::Float          5.010
	    Token::Structure              ;
	Statement
	    Token::Number             1
	    Token::Operator               <
	    Token::Number                 2
	    Token::Structure              ;
};

# QuoteLike::Words=qw<a b> (control)
test_statement 'use Mod qw<a b>;', q{
	Statement::Include
	    Token::Word                  use
	    Token::Word                      Mod
	    Token::QuoteLike::Words          qw<a b>
	    Token::Structure                 ;
};

# QuoteLike::Readline=<a b> (control)
test_statement 'use Mod (<a b>);', q{
	Statement::Include
	    Token::Word                             use
	    Token::Word                                 Mod
	    Structure::List
	        Token::Structure                        (
	        Statement::Expression
	            Token::QuoteLike::Readline              <a b>
	        Token::Structure                        )
	    Token::Structure                            ;
};

# Operator=< (control)
test_statement 'my $n = 1 <2;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             $n
	    Token::Operator           =
	    Token::Number             1
	    Token::Operator           <
	    Token::Number             2
	    Token::Structure          ;
};
{
	my @warned;
	local $SIG{__WARN__} = sub { push @warned, @_ };
	test_document 'use feature <say try>; try { 1 } catch ($e) { 2 }', q{
		Statement::Include
		    Token::Word                     use
		    Token::Word                         feature
		    Token::QuoteLike::Readline          <say try>
		    Token::Structure                    ;
		Statement::Compound
		    Token::Word                     try
		    Structure::Block
		        Token::Structure                {
		        Statement
		            Token::Number                   1
		        Token::Structure                }
		    Token::Word                         catch
		    Structure::List
		        Token::Structure                (
		        Statement::Expression
		            Token::Symbol                   $e
		        Token::Structure                )
		    Structure::Block
		        Token::Structure                {
		        Statement
		            Token::Number                   2
		        Token::Structure                }
	};
	is_deeply \@warned, [],
	  'use feature <say try>; try { 1 } catch ($e) { 2 }: no warning (control)';
}

# §77 -- where perl expects a term, a <...> is a readline or a glob whatever
# its first character is (toke.c yyl_leftpointy: scan_inputsymbol reads to
# the >), so a spaced word list is a glob too: `my @r = ([< 4 5 >], [< 6
# 7 >]); print "@{$r[1]}"` prints 6 7, and `< $s >` globs the words of
# $s.  PPI took a < with whitespace after it for a less-than everywhere
# but after ( ; = , and while -- after [ { => return a binary operator ?
# and after the block of map, grep or sort.
# QuoteLike::Readline=< 4 5 >
test_statement 'my @r = ([< 4 5 >], [< 6 7 >]);', q{
	Statement::Variable
	    Token::Word                                     my
	    Token::Symbol                                       @r
	    Token::Operator                                     =
	    Structure::List
	        Token::Structure                                (
	        Statement
	            Structure::Constructor
	                Token::Structure                                [
	                Statement
	                    Token::QuoteLike::Readline                      < 4 5 >
	                Token::Structure                                ]
	            Token::Operator                                 ,
	            Structure::Constructor
	                Token::Structure                                [
	                Statement
	                    Token::QuoteLike::Readline                      < 6 7 >
	                Token::Structure                                ]
	        Token::Structure                                )
	    Token::Structure                                    ;
};

# QuoteLike::Readline=< a b >
test_statement 'my $h = { < a b > };', q{
	Statement::Variable
	    Token::Word                             my
	    Token::Symbol                               $h
	    Token::Operator                             =
	    Structure::Constructor
	        Token::Structure                        {
	        Statement
	            Token::QuoteLike::Readline              < a b >
	        Token::Structure                        }
	    Token::Structure                            ;
};

# QuoteLike::Readline=< a b >
test_statement 'my %h = (k => < a b >);', q{
	Statement::Variable
	    Token::Word                             my
	    Token::Symbol                               %h
	    Token::Operator                             =
	    Structure::List
	        Token::Structure                        (
	        Statement::Expression
	            Token::Word                             k
	            Token::Operator                         =>
	            Token::QuoteLike::Readline              < a b >
	        Token::Structure                        )
	    Token::Structure                            ;
};

# QuoteLike::Readline=< a b >
test_statement 'return < a b >;', q{
	Statement::Break
	    Token::Word                     return
	    Token::QuoteLike::Readline          < a b >
	    Token::Structure                    ;
};

# QuoteLike::Readline=< ./g-*.t >
test_statement 'my @a = sort < ./g-*.t >;', q{
	Statement::Variable
	    Token::Word                     my
	    Token::Symbol                       @a
	    Token::Operator                     =
	    Token::Word                         sort
	    Token::QuoteLike::Readline          < ./g-*.t >
	    Token::Structure                    ;
};

# QuoteLike::Readline=< a b >
test_statement 'my $c = $x ? < a b > : < c >;', q{
	Statement::Variable
	    Token::Word                     my
	    Token::Symbol                       $c
	    Token::Operator                     =
	    Token::Symbol                       $x
	    Token::Operator                     ?
	    Token::QuoteLike::Readline          < a b >
	    Token::Operator                     :
	    Token::QuoteLike::Readline          < c >
	    Token::Structure                    ;
};

# QuoteLike::Readline=< a >
test_statement 'my @a = ($x . < a >);', q{
	Statement::Variable
	    Token::Word                             my
	    Token::Symbol                               @a
	    Token::Operator                             =
	    Structure::List
	        Token::Structure                        (
	        Statement::Expression
	            Token::Symbol                           $x
	            Token::Operator                         .
	            Token::QuoteLike::Readline              < a >
	        Token::Structure                        )
	    Token::Structure                            ;
};

# QuoteLike::Readline=< $s >
test_statement 'my @w = [ < $s > ];', q{
	Statement::Variable
	    Token::Word                             my
	    Token::Symbol                               @w
	    Token::Operator                             =
	    Structure::Constructor
	        Token::Structure                        [
	        Statement
	            Token::QuoteLike::Readline              < $s >
	        Token::Structure                        ]
	    Token::Structure                            ;
};

# QuoteLike::Readline=< a b >
test_statement 'use Mod < a b >;', q{
	Statement::Include
	    Token::Word                     use
	    Token::Word                         Mod
	    Token::QuoteLike::Readline          < a b >
	    Token::Structure                    ;
};

# QuoteLike::Readline=< a b >
test_statement 'my %h = map { $_ => 1 } < a b >;', q{
	Statement::Variable
	    Token::Word                     my
	    Token::Symbol                       %h
	    Token::Operator                     =
	    Token::Word                         map
	    Structure::Block
	        Token::Structure                {
	        Statement
	            Token::Magic                    $_
	            Token::Operator                     =>
	            Token::Number                       1
	        Token::Structure                }
	    Token::QuoteLike::Readline          < a b >
	    Token::Structure                    ;
};

# QuoteLike::Readline=< a b >
test_statement 'my @g = grep { 1 } < a b >;', q{
	Statement::Variable
	    Token::Word                     my
	    Token::Symbol                       @g
	    Token::Operator                     =
	    Token::Word                         grep
	    Structure::Block
	        Token::Structure                {
	        Statement
	            Token::Number                   1
	        Token::Structure                }
	    Token::QuoteLike::Readline          < a b >
	    Token::Structure                    ;
};

# The controls: the unspaced glob, the spaced one after ( and =, a here-doc
# in the same slot, and the less-thans after a subscript, an element, a
# call, an array, a number, a method name, a builtin that takes no operand
# and a dereference block were right.
# QuoteLike::Readline=<4 5> (control)
test_statement 'my $r = [<4 5>];', q{
	Statement::Variable
	    Token::Word                             my
	    Token::Symbol                               $r
	    Token::Operator                             =
	    Structure::Constructor
	        Token::Structure                        [
	        Statement
	            Token::QuoteLike::Readline              <4 5>
	        Token::Structure                        ]
	    Token::Structure                            ;
};

# QuoteLike::Readline=< 4 5 > (control)
test_statement 'my @r = (< 4 5 >);', q{
	Statement::Variable
	    Token::Word                             my
	    Token::Symbol                               @r
	    Token::Operator                             =
	    Structure::List
	        Token::Structure                        (
	        Statement::Expression
	            Token::QuoteLike::Readline              < 4 5 >
	        Token::Structure                        )
	    Token::Structure                            ;
};

# QuoteLike::Readline=< a b > (control)
test_statement 'my @a = < a b >;', q{
	Statement::Variable
	    Token::Word                     my
	    Token::Symbol                       @a
	    Token::Operator                     =
	    Token::QuoteLike::Readline          < a b >
	    Token::Structure                    ;
};

# HereDoc=<<"E" (control)
test_document q{
	my @a = ([<<"E", 1]);
	x
	E
}, q{
	Statement::Variable
	    Token::Word                          my
	    Token::Symbol                            @a
	    Token::Operator                          =
	    Structure::List
	        Token::Structure                     (
	        Statement
	            Structure::Constructor
	                Token::Structure                     [
	                Statement
	                    Token::HereDoc                       <<"E"
	                    Token::Operator                      ,
	                    Token::Number                        1
	                Token::Structure                     ]
	        Token::Structure                     )
	    Token::Structure                         ;
};

# Operator=< (control)
test_statement 'print 1 if $h{a} < 2 and 2 > $h{a};', q{
	Token::Word                print
	Token::Number                  1
	Token::Word                    if
	Token::Symbol                  $h
	Structure::Subscript
	    Token::Structure           {
	    Statement::Expression
	        Token::Word                a
	    Token::Structure           }
	Token::Operator                <
	Token::Number                  2
	Token::Operator                and
	Token::Number                  2
	Token::Operator                >
	Token::Symbol                  $h
	Structure::Subscript
	    Token::Structure           {
	    Statement::Expression
	        Token::Word                a
	    Token::Structure           }
	Token::Structure               ;
};

# Operator=< (control)
test_statement 'print 1 if $a[$i] < $b and $b > 1;', q{
	Token::Word                print
	Token::Number                  1
	Token::Word                    if
	Token::Symbol                  $a
	Structure::Subscript
	    Token::Structure           [
	    Statement::Expression
	        Token::Symbol              $i
	    Token::Structure           ]
	Token::Operator                <
	Token::Symbol                  $b
	Token::Operator                and
	Token::Symbol                  $b
	Token::Operator                >
	Token::Number                  1
	Token::Structure               ;
};

# Operator=< (control)
test_statement 'print 1 if f() < 3 and 3 > f();', q{
	Token::Word           print
	Token::Number             1
	Token::Word               if
	Token::Word               f
	Structure::List
	    Token::Structure      (
	    Token::Structure      )
	Token::Operator           <
	Token::Number             3
	Token::Operator           and
	Token::Number             3
	Token::Operator           >
	Token::Word               f
	Structure::List
	    Token::Structure      (
	    Token::Structure      )
	Token::Structure          ;
};

# Operator=< (control)
test_statement 'print 1 if @a < 3 and 3 > @a;', q{
	Token::Word       print
	Token::Number         1
	Token::Word           if
	Token::Symbol         @a
	Token::Operator       <
	Token::Number         3
	Token::Operator       and
	Token::Number         3
	Token::Operator       >
	Token::Symbol         @a
	Token::Structure      ;
};

# Operator=< (control)
test_statement 'print 1 if 1 < $x and $x > 1;', q{
	Token::Word       print
	Token::Number         1
	Token::Word           if
	Token::Number         1
	Token::Operator       <
	Token::Symbol         $x
	Token::Operator       and
	Token::Symbol         $x
	Token::Operator       >
	Token::Number         1
	Token::Structure      ;
};

# Operator=< (control)
test_statement 'print 1 if $o->size < 3 and 3 > 1;', q{
	Token::Word       print
	Token::Number         1
	Token::Word           if
	Token::Symbol         $o
	Token::Operator       ->
	Token::Word           size
	Token::Operator       <
	Token::Number         3
	Token::Operator       and
	Token::Number         3
	Token::Operator       >
	Token::Number         1
	Token::Structure      ;
};

# Operator=< (control)
test_statement 'print 1 if time < 2**40 and 1 > 0;', q{
	Token::Word       print
	Token::Number         1
	Token::Word           if
	Token::Word           time
	Token::Operator       <
	Token::Number         2
	Token::Operator       **
	Token::Number         40
	Token::Operator       and
	Token::Number         1
	Token::Operator       >
	Token::Number         0
	Token::Structure      ;
};

# Operator=< (control)
test_statement 'print 1 if @{$r} < 3 and @{$r} > 1;', q{
	Token::Word            print
	Token::Number              1
	Token::Word                if
	Token::Cast                @
	Structure::Block
	    Token::Structure       {
	    Statement
	        Token::Symbol          $r
	    Token::Structure       }
	Token::Operator            <
	Token::Number              3
	Token::Operator            and
	Token::Cast                @
	Structure::Block
	    Token::Structure       {
	    Statement
	        Token::Symbol          $r
	    Token::Structure       }
	Token::Operator            >
	Token::Number              1
	Token::Structure           ;
};

# §78 -- after an operator, a \ or a named unary operator such as defined
# and ref, perl expects a term, and a { there is always an anonymous hash
# (toke.c yyl_leftcurly: under XTERM the { is HASHBRACK, whatever follows
# it): `my @l = (3, 4); print "no" if not { map { $_ => 1 } @l }->{5}`
# prints no.  PPI made the { a block after every operator but the few its
# table names (= || && // ? : , => +), and after these words.
# the { is an anonymous hash
test_statement 'print 1 if not { a => 1 }->{b};', q{
	Token::Word                print
	Token::Number                  1
	Token::Word                    if
	Token::Operator                not
	Structure::Constructor
	    Token::Structure           {
	    Statement::Expression
	        Token::Word                a
	        Token::Operator            =>
	        Token::Number              1
	    Token::Structure           }
	Token::Operator                ->
	Structure::Subscript
	    Token::Structure           {
	    Statement::Expression
	        Token::Word                b
	    Token::Structure           }
	Token::Structure               ;
};

# the { is an anonymous hash
test_statement 'my $y = !{ a => 1 }->{b};', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $y
	    Token::Operator                    =
	    Token::Operator                    !
	    Structure::Constructor
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	            Token::Operator                =>
	            Token::Number                  1
	        Token::Structure               }
	    Token::Operator                    ->
	    Structure::Subscript
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    b
	        Token::Structure               }
	    Token::Structure                   ;
};

# the { is an anonymous hash
test_statement 'my $y = -{ a => 2 }->{a};', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $y
	    Token::Operator                    =
	    Token::Operator                    -
	    Structure::Constructor
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	            Token::Operator                =>
	            Token::Number                  2
	        Token::Structure               }
	    Token::Operator                    ->
	    Structure::Subscript
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	        Token::Structure               }
	    Token::Structure                   ;
};

# the { is an anonymous hash
test_statement 'my $y = ~{ a => 2 }->{a};', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $y
	    Token::Operator                    =
	    Token::Operator                    ~
	    Structure::Constructor
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	            Token::Operator                =>
	            Token::Number                  2
	        Token::Structure               }
	    Token::Operator                    ->
	    Structure::Subscript
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	        Token::Structure               }
	    Token::Structure                   ;
};

# the { is an anonymous hash
test_statement 'my $y = \{ a => 2 };', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $y
	    Token::Operator                    =
	    Token::Cast                        \
	    Structure::Constructor
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	            Token::Operator                =>
	            Token::Number                  2
	        Token::Structure               }
	    Token::Structure                   ;
};

# the { is an anonymous hash
test_statement 'my $y = defined { a => 2 }->{a};', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $y
	    Token::Operator                    =
	    Token::Word                        defined
	    Structure::Constructor
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	            Token::Operator                =>
	            Token::Number                  2
	        Token::Structure               }
	    Token::Operator                    ->
	    Structure::Subscript
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	        Token::Structure               }
	    Token::Structure                   ;
};

# the { is an anonymous hash
test_statement 'my $y = ref { a => 2 };', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $y
	    Token::Operator                    =
	    Token::Word                        ref
	    Structure::Constructor
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	            Token::Operator                =>
	            Token::Number                  2
	        Token::Structure               }
	    Token::Structure                   ;
};

# the { is an anonymous hash
test_statement 'my $y = 1 and { a => 1 }->{a};', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $y
	    Token::Operator                    =
	    Token::Number                      1
	    Token::Operator                    and
	    Structure::Constructor
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	            Token::Operator                =>
	            Token::Number                  1
	        Token::Structure               }
	    Token::Operator                    ->
	    Structure::Subscript
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	        Token::Structure               }
	    Token::Structure                   ;
};

# the { is an anonymous hash
test_statement 'my $y = $x . { a => 1 }->{a};', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $y
	    Token::Operator                    =
	    Token::Symbol                      $x
	    Token::Operator                    .
	    Structure::Constructor
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	            Token::Operator                =>
	            Token::Number                  1
	        Token::Structure               }
	    Token::Operator                    ->
	    Structure::Subscript
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	        Token::Structure               }
	    Token::Structure                   ;
};

# the { is an anonymous hash
test_statement 'my $y = not { map { $_ => 1 } @l }->{4};', q{
	Statement::Variable
	    Token::Word                          my
	    Token::Symbol                            $y
	    Token::Operator                          =
	    Token::Operator                          not
	    Structure::Constructor
	        Token::Structure                     {
	        Statement
	            Token::Word                          map
	            Structure::Block
	                Token::Structure                     {
	                Statement
	                    Token::Magic                         $_
	                    Token::Operator                          =>
	                    Token::Number                            1
	                Token::Structure                     }
	            Token::Symbol                        @l
	        Token::Structure                     }
	    Token::Operator                          ->
	    Structure::Subscript
	        Token::Structure                     {
	        Statement::Expression
	            Token::Number                        4
	        Token::Structure                     }
	    Token::Structure                         ;
};

# The controls: after do, sub, eval, map, grep and sort, after the ) of a
# condition, at a statement's start and after a dereferencing sigil the {
# opens a block; after + = and return it was already a hash.
# the first { is a Structure::Block (control)
test_statement 'my $x = not do { 1 };', q{
	Statement::Variable
	    Token::Word                my
	    Token::Symbol                  $x
	    Token::Operator                =
	    Token::Operator                not
	    Token::Word                    do
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	    Token::Structure               ;
};

# the first { is a Structure::Block (control)
test_statement 'my $y = !sub { 0 }->();', q{
	Statement::Variable
	    Token::Word                my
	    Token::Symbol                  $y
	    Token::Operator                =
	    Token::Operator                !
	    Token::Word                    sub
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              0
	        Token::Structure           }
	    Token::Operator                ->
	    Structure::List
	        Token::Structure           (
	        Token::Structure           )
	    Token::Structure               ;
};

# the first { is a Structure::Block (control)
test_statement 'my $y = !eval { 0 };', q{
	Statement::Variable
	    Token::Word                my
	    Token::Symbol                  $y
	    Token::Operator                =
	    Token::Operator                !
	    Token::Word                    eval
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              0
	        Token::Structure           }
	    Token::Structure               ;
};

# the first { is a Structure::Block (control)
test_statement 'my @m = map { $_ * 2 } @l;', q{
	Statement::Variable
	    Token::Word                  my
	    Token::Symbol                    @m
	    Token::Operator                  =
	    Token::Word                      map
	    Structure::Block
	        Token::Structure             {
	        Statement
	            Token::Magic                 $_
	            Token::Operator                  *
	            Token::Number                    2
	        Token::Structure             }
	    Token::Symbol                    @l
	    Token::Structure                 ;
};

# the first { is a Structure::Block (control)
test_statement 'my @g = grep { $_ } @l;', q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 @g
	    Token::Operator               =
	    Token::Word                   grep
	    Structure::Block
	        Token::Structure          {
	        Statement
	            Token::Magic              $_
	        Token::Structure          }
	    Token::Symbol                 @l
	    Token::Structure              ;
};

# the first { is a Structure::Block (control)
test_statement 'my @s = sort { $b <=> $a } @l;', q{
	Statement::Variable
	    Token::Word                  my
	    Token::Symbol                    @s
	    Token::Operator                  =
	    Token::Word                      sort
	    Structure::Block
	        Token::Structure             {
	        Statement
	            Token::Symbol                $b
	            Token::Operator                  <=>
	            Token::Symbol                    $a
	        Token::Structure             }
	    Token::Symbol                    @l
	    Token::Structure                 ;
};

# the first { is a Structure::Block (control)
test_statement 'if ($x) { 1 }', q{
	Statement::Compound
	    Token::Word                    if
	    Structure::Condition
	        Token::Structure               (
	        Statement::Expression
	            Token::Symbol                  $x
	        Token::Structure               )
	    Structure::Block
	        Token::Structure               {
	        Statement
	            Token::Number                  1
	        Token::Structure               }
};

# the first { is a Structure::Block (control)
test_document '1; { print 1 }', q{
	Statement
	    Token::Number              1
	    Token::Structure               ;
	Statement::Compound
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Word                print
	            Token::Number                  1
	        Token::Structure           }
};

# the first { is a Structure::Block (control)
test_statement 'my $n = 1 + @{$r};', q{
	Statement::Variable
	    Token::Word                my
	    Token::Symbol                  $n
	    Token::Operator                =
	    Token::Number                  1
	    Token::Operator                +
	    Token::Cast                    @
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Symbol              $r
	        Token::Structure           }
	    Token::Structure               ;
};

# the first { is a Structure::Block (control)
test_statement '*{"x"} = sub { 1 };', q{
	Token::Cast                   *
	Structure::Block
	    Token::Structure              {
	    Statement
	        Token::Quote::Double          "x"
	    Token::Structure              }
	Token::Operator                   =
	Token::Word                       sub
	Structure::Block
	    Token::Structure              {
	    Statement
	        Token::Number                 1
	    Token::Structure              }
	Token::Structure                  ;
};

# the first { is a Structure::Constructor (control)
test_statement 'my $y = +{ a => 2 }->{a};', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $y
	    Token::Operator                    =
	    Token::Operator                    +
	    Structure::Constructor
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	            Token::Operator                =>
	            Token::Number                  2
	        Token::Structure               }
	    Token::Operator                    ->
	    Structure::Subscript
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	        Token::Structure               }
	    Token::Structure                   ;
};

# the first { is a Structure::Constructor (control)
test_statement 'my $y = { a => 2 };', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $y
	    Token::Operator                    =
	    Structure::Constructor
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	            Token::Operator                =>
	            Token::Number                  2
	        Token::Structure               }
	    Token::Structure                   ;
};

# the first { is a Structure::Constructor (control)
test_statement 'return { a => 2 };', q{
	Statement::Break
	    Token::Word                    return
	    Structure::Constructor
	        Token::Structure               {
	        Statement::Expression
	            Token::Word                    a
	            Token::Operator                =>
	            Token::Number                  2
	        Token::Structure               }
	    Token::Structure                   ;
};

# §79 -- under the class feature `method NAME` declares a method, and perl
# reads the word after method as its name whatever it is spelled like
# (toke.c: KEY_method forces the next word, as KEY_sub does), so a method
# named x, y or s is a Statement::Sub: `use feature "class"; class C {
# method x { 7 } } print C->new->x` prints 7.  PPI read the x as the
# repetition operator after a word and the y and s as a transliteration and
# a substitution, which swallowed the method body.
# method x / y / s / q { ... }: four methods, by those names
test_document q{
	use feature "class";
	class C { method x { 1 } method y { 2 } method s { 3 } method q { 4 } }
}, q{
	Statement::Include
	    Token::Word                        use
	    Token::Word                            feature
	    Token::Quote::Double                   "class"
	    Token::Structure                       ;
	Statement::Package
	    Token::Word                        class
	    Token::Word                            C
	    Structure::Block
	        Token::Structure                   {
	        Statement::Sub
	            Token::Word                        method
	            Token::Word                            x
	            Structure::Block
	                Token::Structure                   {
	                Statement
	                    Token::Number                      1
	                Token::Structure                   }
	        Statement::Sub
	            Token::Word                        method
	            Token::Word                            y
	            Structure::Block
	                Token::Structure                   {
	                Statement
	                    Token::Number                      2
	                Token::Structure                   }
	        Statement::Sub
	            Token::Word                        method
	            Token::Word                            s
	            Structure::Block
	                Token::Structure                   {
	                Statement
	                    Token::Number                      3
	                Token::Structure                   }
	        Statement::Sub
	            Token::Word                        method
	            Token::Word                            q
	            Structure::Block
	                Token::Structure                   {
	                Statement
	                    Token::Number                      4
	                Token::Structure                   }
	        Token::Structure                   }
};

# The controls: a method named like a plain word, and sub x / sub y outside
# a class, were right.
# method z, sub x, sub y: subs by their names (control)
test_document q{
	use feature "class";
	class C { method z { 4 } } sub x { 1 } sub y { 2 }
}, q{
	Statement::Include
	    Token::Word                        use
	    Token::Word                            feature
	    Token::Quote::Double                   "class"
	    Token::Structure                       ;
	Statement::Package
	    Token::Word                        class
	    Token::Word                            C
	    Structure::Block
	        Token::Structure                   {
	        Statement::Sub
	            Token::Word                        method
	            Token::Word                            z
	            Structure::Block
	                Token::Structure                   {
	                Statement
	                    Token::Number                      4
	                Token::Structure                   }
	        Token::Structure                   }
	Statement::Sub
	    Token::Word                        sub
	    Token::Word                            x
	    Structure::Block
	        Token::Structure                   {
	        Statement
	            Token::Number                      1
	        Token::Structure                   }
	Statement::Sub
	    Token::Word                        sub
	    Token::Word                            y
	    Structure::Block
	        Token::Structure                   {
	        Statement
	            Token::Number                      2
	        Token::Structure                   }
};

# §80 -- in the indirect-object slot of sort (sort SUBREF LIST) perl reads
# what follows the scalar as it does in print's filehandle slot: toke.c's
# case '$' has one rule for every list operator that takes an indirect
# object, sort included, so a sign or a dot glued to a number, a % or a *
# glued to a name and a / with no space after it start the list:
# `my $by = sub { $b <=> $a }; print join ",", sort $by -1, 0` prints
# 0,-1 and `sort $by .5, .2` sorts 0.5 and 0.2.  PPI applied the
# rule after print, printf, say, exec and system, not after sort.
# Number=-1
test_statement 'my @s = sort $by -1, 0;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             @s
	    Token::Operator           =
	    Token::Word               sort
	    Token::Symbol             $by
	    Token::Number             -1
	    Token::Operator           ,
	    Token::Number             0
	    Token::Structure          ;
};

# Number::Float=.5
test_statement 'my @s = sort $by .5, .2;', q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 @s
	    Token::Operator               =
	    Token::Word                   sort
	    Token::Symbol                 $by
	    Token::Number::Float          .5
	    Token::Operator               ,
	    Token::Number::Float          .2
	    Token::Structure              ;
};

# Symbol=%h
test_statement 'my @s = sort $by %h;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             @s
	    Token::Operator           =
	    Token::Word               sort
	    Token::Symbol             $by
	    Token::Symbol             %h
	    Token::Structure          ;
};

# Symbol=*STDOUT
test_statement 'my @s = sort $by *STDOUT;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             @s
	    Token::Operator           =
	    Token::Word               sort
	    Token::Symbol             $by
	    Token::Symbol             *STDOUT
	    Token::Structure          ;
};

# Regexp::Match=/(\w)(\w)/
test_statement 'my @s = sort $by /(\w)(\w)/, 1;', q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 @s
	    Token::Operator               =
	    Token::Word                   sort
	    Token::Symbol                 $by
	    Token::Regexp::Match          /(\w)(\w)/
	    Token::Operator               ,
	    Token::Number                 1
	    Token::Structure              ;
};

# The controls: the spaced operators after the scalar, a dot before a
# string, the keyword x, a list that starts with an array and a word
# spelled x3 were right.
# Operator=- (control)
test_statement 'my @s = sort $x - 1, 0;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             @s
	    Token::Operator           =
	    Token::Word               sort
	    Token::Symbol             $x
	    Token::Operator           -
	    Token::Number             1
	    Token::Operator           ,
	    Token::Number             0
	    Token::Structure          ;
};

# Operator=% (control)
test_statement 'my @s = sort $x % 2;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             @s
	    Token::Operator           =
	    Token::Word               sort
	    Token::Symbol             $x
	    Token::Operator           %
	    Token::Number             2
	    Token::Structure          ;
};

# Operator=* (control)
test_statement 'my @s = sort $x * 2;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             @s
	    Token::Operator           =
	    Token::Word               sort
	    Token::Symbol             $x
	    Token::Operator           *
	    Token::Number             2
	    Token::Structure          ;
};

# Operator=/ (control)
test_statement 'my @s = sort $x / 3, 1;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             @s
	    Token::Operator           =
	    Token::Word               sort
	    Token::Symbol             $x
	    Token::Operator           /
	    Token::Number             3
	    Token::Operator           ,
	    Token::Number             1
	    Token::Structure          ;
};

# Operator=x (control)
test_statement 'my @s = sort $x x 3;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             @s
	    Token::Operator           =
	    Token::Word               sort
	    Token::Symbol             $x
	    Token::Operator           x
	    Token::Number             3
	    Token::Structure          ;
};

# Operator=. (control)
test_statement 'my @s = sort $x . "a";', q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 @s
	    Token::Operator               =
	    Token::Word                   sort
	    Token::Symbol                 $x
	    Token::Operator               .
	    Token::Quote::Double          "a"
	    Token::Structure              ;
};

# Symbol=@l (control)
test_statement 'my @s = sort $by @l;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             @s
	    Token::Operator           =
	    Token::Word               sort
	    Token::Symbol             $by
	    Token::Symbol             @l
	    Token::Structure          ;
};

# Word=x3 (control)
test_statement 'my @s = sort $by x3();', q{
	Statement::Variable
	    Token::Word               my
	    Token::Symbol                 @s
	    Token::Operator               =
	    Token::Word                   sort
	    Token::Symbol                 $by
	    Token::Word                   x3
	    Structure::List
	        Token::Structure          (
	        Token::Structure          )
	    Token::Structure              ;
};

# §80, the readline -- in the same slot a < glued to an identifier starts the
# list too (toke.c, case '$': < before an identifier start is XTERM there), so
# `print $fh <DATA>` copies the DATA lines to $fh and `sort $by <FH>` sorts
# the lines of FH.  PPI read the < after the scalar as a less-than.
# QuoteLike::Readline=<FH>
test_statement 'my @s = sort $by <FH>;', q{
	Statement::Variable
	    Token::Word                     my
	    Token::Symbol                       @s
	    Token::Operator                     =
	    Token::Word                         sort
	    Token::Symbol                       $by
	    Token::QuoteLike::Readline          <FH>
	    Token::Structure                    ;
};

# QuoteLike::Readline=<DATA>
test_statement 'print $fh <DATA>;', q{
	Token::Word                 print
	Token::Symbol                   $fh
	Token::QuoteLike::Readline      <DATA>
	Token::Structure                ;
};

# QuoteLike::Readline=<STDIN>
test_statement 'printf $fh <STDIN>;', q{
	Token::Word                 printf
	Token::Symbol                   $fh
	Token::QuoteLike::Readline      <STDIN>
	Token::Structure                ;
};

# The controls: a spaced < and a < before a number or a variable stay the
# less-than (perl: `print $fh <$in>` is a syntax error, `$x <4` compares).
# Operator=< (control)
test_statement 'my @s = sort $x < 4;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             @s
	    Token::Operator           =
	    Token::Word               sort
	    Token::Symbol             $x
	    Token::Operator           <
	    Token::Number             4
	    Token::Structure          ;
};

# Operator=< (control)
test_statement 'my @s = sort $x <4;', q{
	Statement::Variable
	    Token::Word           my
	    Token::Symbol             @s
	    Token::Operator           =
	    Token::Word               sort
	    Token::Symbol             $x
	    Token::Operator           <
	    Token::Number             4
	    Token::Structure          ;
};

# Operator=< (control)
test_statement 'print $x < $y;', q{
	Token::Word       print
	Token::Symbol         $x
	Token::Operator       <
	Token::Symbol         $y
	Token::Structure      ;
};

# §81 -- after an opening [ perl expects a term, the first element of an
# anonymous array or a subscript's index, so a / there starts a match
# (toke.c yyl_slash: scan_pat unless PL_expect is XOPERATOR):
# `$_ = "xbxb"; my $r = [ /b/g ]; print scalar @$r` prints 2, and
# `$a[ /x/ ? 0 : 1 ]` is the element the match picks.  PPI's / arm took a
# match after ( { and ;, and a division after [.
TODO: {
	local $TODO = 'PCL §81: a / after an opening [ is a division';

	# the match /b/g
	test_statement 'my $r = [ /b/g ];', q{
		Statement::Variable
		    Token::Word                       my
		    Token::Symbol                         $r
		    Token::Operator                       =
		    Structure::Constructor
		        Token::Structure                  [
		        Statement
		            Token::Regexp::Match              /b/g
		        Token::Structure                  ]
		    Token::Structure                      ;
	};

	# the match /(b)/
	test_statement 'my $r = [ /(b)/ ];', q{
		Statement::Variable
		    Token::Word                       my
		    Token::Symbol                         $r
		    Token::Operator                       =
		    Structure::Constructor
		        Token::Structure                  [
		        Statement
		            Token::Regexp::Match              /(b)/
		        Token::Structure                  ]
		    Token::Structure                      ;
	};

	# the match /(.)b/g
	test_statement 'my @r = map [ /(.)b/g ], @l;', q{
		Statement::Variable
		    Token::Word                       my
		    Token::Symbol                         @r
		    Token::Operator                       =
		    Token::Word                           map
		    Structure::Constructor
		        Token::Structure                  [
		        Statement
		            Token::Regexp::Match              /(.)b/g
		        Token::Structure                  ]
		    Token::Operator                       ,
		    Token::Symbol                         @l
		    Token::Structure                      ;
	};

	# the match //
	test_statement 'my $r = [ //, 1 ];', q{
		Statement::Variable
		    Token::Word                       my
		    Token::Symbol                         $r
		    Token::Operator                       =
		    Structure::Constructor
		        Token::Structure                  [
		        Statement
		            Token::Regexp::Match              //
		            Token::Operator                   ,
		            Token::Number                     1
		        Token::Structure                  ]
		    Token::Structure                      ;
	};

	# the match /a/
	test_statement 'my $r = [ /a/, /b/ ];', q{
		Statement::Variable
		    Token::Word                       my
		    Token::Symbol                         $r
		    Token::Operator                       =
		    Structure::Constructor
		        Token::Structure                  [
		        Statement
		            Token::Regexp::Match              /a/
		            Token::Operator                   ,
		            Token::Regexp::Match              /b/
		        Token::Structure                  ]
		    Token::Structure                      ;
	};

	# the match /a/
	test_statement 'my $r = [[ /a/ ], [ /z/ ]];', q{
		Statement::Variable
		    Token::Word                               my
		    Token::Symbol                                 $r
		    Token::Operator                               =
		    Structure::Constructor
		        Token::Structure                          [
		        Statement
		            Structure::Constructor
		                Token::Structure                          [
		                Statement
		                    Token::Regexp::Match                      /a/
		                Token::Structure                          ]
		            Token::Operator                           ,
		            Structure::Constructor
		                Token::Structure                          [
		                Statement
		                    Token::Regexp::Match                      /z/
		                Token::Structure                          ]
		        Token::Structure                          ]
		    Token::Structure                              ;
	};

	# the match /b/
	test_statement 'my $r = [/b/];', q{
		Statement::Variable
		    Token::Word                       my
		    Token::Symbol                         $r
		    Token::Operator                       =
		    Structure::Constructor
		        Token::Structure                  [
		        Statement
		            Token::Regexp::Match              /b/
		        Token::Structure                  ]
		    Token::Structure                      ;
	};

	# the match /=/
	test_statement 'my $r = [ /=/ ];', q{
		Statement::Variable
		    Token::Word                       my
		    Token::Symbol                         $r
		    Token::Operator                       =
		    Structure::Constructor
		        Token::Structure                  [
		        Statement
		            Token::Regexp::Match              /=/
		        Token::Structure                  ]
		    Token::Structure                      ;
	};

	# the match /x/
	test_statement 'print $a[ /x/ ? 0 : 1 ];', q{
		Token::Word                   print
		Token::Symbol                     $a
		Structure::Subscript
		    Token::Structure              [
		    Statement::Expression
		        Token::Regexp::Match          /x/
		        Token::Operator               ?
		        Token::Number                 0
		        Token::Operator               :
		        Token::Number                 1
		    Token::Structure              ]
		Token::Structure                  ;
	};
}

# The controls: a / after ( { , or + was a match, and after [ when the
# pattern starts with ^; a / after a closing ] or ), a subscript's }, a
# number or a variable divides, also inside the brackets.
# Regexp::Match=/^a/ (control)
test_statement 'my $r = [ /^a/ ];', q{
	Statement::Variable
	    Token::Word                       my
	    Token::Symbol                         $r
	    Token::Operator                       =
	    Structure::Constructor
	        Token::Structure                  [
	        Statement
	            Token::Regexp::Match              /^a/
	        Token::Structure                  ]
	    Token::Structure                      ;
};

# Regexp::Match=/x/ (control)
test_statement 'print $h{ /x/ };', q{
	Token::Word                   print
	Token::Symbol                     $h
	Structure::Subscript
	    Token::Structure              {
	    Statement::Expression
	        Token::Regexp::Match          /x/
	    Token::Structure              }
	Token::Structure                  ;
};

# Regexp::Match=/a/ (control)
test_statement 'my $h = { /a/ => 1 };', q{
	Statement::Variable
	    Token::Word                       my
	    Token::Symbol                         $h
	    Token::Operator                       =
	    Structure::Constructor
	        Token::Structure                  {
	        Statement
	            Token::Regexp::Match              /a/
	            Token::Operator                   =>
	            Token::Number                     1
	        Token::Structure                  }
	    Token::Structure                      ;
};

# Regexp::Match=/a/ (control)
test_statement 'my @r = ( /a/ );', q{
	Statement::Variable
	    Token::Word                       my
	    Token::Symbol                         @r
	    Token::Operator                       =
	    Structure::List
	        Token::Structure                  (
	        Statement::Expression
	            Token::Regexp::Match              /a/
	        Token::Structure                  )
	    Token::Structure                      ;
};

# Regexp::Match=/a/ (control)
test_statement 'my $r = [ 0, /a/ ];', q{
	Statement::Variable
	    Token::Word                       my
	    Token::Symbol                         $r
	    Token::Operator                       =
	    Structure::Constructor
	        Token::Structure                  [
	        Statement
	            Token::Number                     0
	            Token::Operator                   ,
	            Token::Regexp::Match              /a/
	        Token::Structure                  ]
	    Token::Structure                      ;
};

# Regexp::Match=/b/ (control)
test_statement 'my $r = [ +/b/ ];', q{
	Statement::Variable
	    Token::Word                       my
	    Token::Symbol                         $r
	    Token::Operator                       =
	    Structure::Constructor
	        Token::Structure                  [
	        Statement
	            Token::Operator                   +
	            Token::Regexp::Match              /b/
	        Token::Structure                  ]
	    Token::Structure                      ;
};

# a division (control)
test_statement 'print $x[1] / 2;', q{
	Token::Word                print
	Token::Symbol                  $x
	Structure::Subscript
	    Token::Structure           [
	    Statement::Expression
	        Token::Number              1
	    Token::Structure           ]
	Token::Operator                /
	Token::Number                  2
	Token::Structure               ;
};

# a division (control)
test_statement 'print $a[$i]/$b[$i];', q{
	Token::Word                print
	Token::Symbol                  $a
	Structure::Subscript
	    Token::Structure           [
	    Statement::Expression
	        Token::Symbol              $i
	    Token::Structure           ]
	Token::Operator                /
	Token::Symbol                  $b
	Structure::Subscript
	    Token::Structure           [
	    Statement::Expression
	        Token::Symbol              $i
	    Token::Structure           ]
	Token::Structure               ;
};

# a division (control)
test_statement 'print $a[1] / 2 / 2;', q{
	Token::Word                print
	Token::Symbol                  $a
	Structure::Subscript
	    Token::Structure           [
	    Statement::Expression
	        Token::Number              1
	    Token::Structure           ]
	Token::Operator                /
	Token::Number                  2
	Token::Operator                /
	Token::Number                  2
	Token::Structure               ;
};

# a division (control)
test_statement 'my $v = (8) / 2;', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $v
	    Token::Operator                    =
	    Structure::List
	        Token::Structure               (
	        Statement::Expression
	            Token::Number                  8
	        Token::Structure               )
	    Token::Operator                    /
	    Token::Number                      2
	    Token::Structure                   ;
};

# a division (control)
test_statement 'print $h{k} / 2 / 3;', q{
	Token::Word                print
	Token::Symbol                  $h
	Structure::Subscript
	    Token::Structure           {
	    Statement::Expression
	        Token::Word                k
	    Token::Structure           }
	Token::Operator                /
	Token::Number                  2
	Token::Operator                /
	Token::Number                  3
	Token::Structure               ;
};

# a division (control)
test_statement 'my $r = [ 4 / 2 ];', q{
	Statement::Variable
	    Token::Word                  my
	    Token::Symbol                    $r
	    Token::Operator                  =
	    Structure::Constructor
	        Token::Structure             [
	        Statement
	            Token::Number                4
	            Token::Operator              /
	            Token::Number                2
	        Token::Structure             ]
	    Token::Structure                 ;
};

# a division (control)
test_statement 'my $r = [ $x / $y / $z ];', q{
	Statement::Variable
	    Token::Word                  my
	    Token::Symbol                    $r
	    Token::Operator                  =
	    Structure::Constructor
	        Token::Structure             [
	        Statement
	            Token::Symbol                $x
	            Token::Operator              /
	            Token::Symbol                $y
	            Token::Operator              /
	            Token::Symbol                $z
	        Token::Structure             ]
	    Token::Structure                 ;
};

# a division (control)
test_statement 'print $m[0][0] / 2;', q{
	Token::Word                print
	Token::Symbol                  $m
	Structure::Subscript
	    Token::Structure           [
	    Statement::Expression
	        Token::Number              0
	    Token::Structure           ]
	Structure::Subscript
	    Token::Structure           [
	    Statement::Expression
	        Token::Number              0
	    Token::Structure           ]
	Token::Operator                /
	Token::Number                  2
	Token::Structure               ;
};

# a division (control)
test_statement 'my $v = [8]->[0] / 2;', q{
	Statement::Variable
	    Token::Word                    my
	    Token::Symbol                      $v
	    Token::Operator                    =
	    Structure::Constructor
	        Token::Structure               [
	        Statement
	            Token::Number                  8
	        Token::Structure               ]
	    Token::Operator                    ->
	    Structure::Subscript
	        Token::Structure               [
	        Statement::Expression
	            Token::Number                  0
	        Token::Structure               ]
	    Token::Operator                    /
	    Token::Number                      2
	    Token::Structure                   ;
};
