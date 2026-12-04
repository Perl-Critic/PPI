package PPI::Token::Whitespace;

=pod

=head1 NAME

PPI::Token::Whitespace - Tokens representing ordinary white space

=head1 INHERITANCE

  PPI::Token::Whitespace
  isa PPI::Token
      isa PPI::Element

=head1 DESCRIPTION

As a full "round-trip" parser, PPI records every last byte in a
file and ensure that it is included in the L<PPI::Document> object.

This even includes whitespace. In fact, Perl documents are seen
as "floating in a sea of whitespace", and thus any document will
contain vast quantities of C<PPI::Token::Whitespace> objects.

For the most part, you shouldn't notice them. Or at least, you
shouldn't B<have> to notice them.

This means doing things like consistently using the "S for significant"
series of L<PPI::Node> and L<PPI::Element> methods to do things.

If you want the nth child element, you should be using C<schild> rather
than C<child>, and likewise C<snext_sibling>, C<sprevious_sibling>, and
so on and so forth.

=head1 METHODS

Again, for the most part you should really B<not> need to do anything
very significant with whitespace.

But there are a couple of convenience methods provided, beyond those
provided by the parent L<PPI::Token> and L<PPI::Element> classes.

=cut

use strict;
use Clone      ();
use PPI::Token ();

our $VERSION = '1.292';

our @ISA = "PPI::Token";

=pod

=head2 null

Because L<PPI> sees documents as sitting on a sort of substrate made of
whitespace, there are a couple of corner cases that get particularly
nasty if they don't find whitespace in certain places.

Imagine walking down the beach to go into the ocean, and then quite
unexpectedly falling off the side of the planet. Well it's somewhat
equivalent to that, including the whole screaming death bit.

The C<null> method is a convenience provided to get some internals
out of some of these corner cases.

Specifically it create a whitespace token that represents nothing,
or at least the null string C<''>. It's a handy way to have some
"whitespace" right where you need it, without having to have any
actual characters.

=cut

my $null;

sub null {
	$null ||= $_[0]->new('');
	Clone::clone($null);
}

### XS -> PPI/XS.xs:_PPI_Token_Whitespace__significant 0.900+
sub significant() { '' }

=pod

=head2 tidy

C<tidy> is a convenience method for removing unneeded whitespace.

Specifically, it removes any whitespace from the end of a line.

Note that this B<doesn't> include POD, where you may well need
to keep certain types of whitespace. The entire POD chunk lives
in its own L<PPI::Token::Pod> object.

=cut

sub tidy {
	$_[0]->{content} =~ s/^\s+?(?>\n)//;
	1;
}





#####################################################################
# Parsing Methods

# Build the class and commit maps
my %COMMITMAP = (
	map( { ord $_ => 'PPI::Token::Word' } 'a' .. 'u', 'A' .. 'Z', qw" w y z _ " ),    # no v or x
	map( { ord $_ => 'PPI::Token::Structure' } qw" ; [ ] { } ) " ),
	ord '#' => 'PPI::Token::Comment',
	ord 'v' => 'PPI::Token::Number::Version',
);
my %CLASSMAP = (
	map( { ord $_ => 'Number' } 0 .. 9 ),
	map( { ord $_ => 'Operator' } qw" = ? | + > . ! ~ ^ " ),
	map( { ord $_ => 'Unknown' } qw" * $ @ & : % " ),
	ord ','  => 'PPI::Token::Operator',
	ord "'"  => 'Quote::Single',
	ord '"'  => 'Quote::Double',
	ord '`'  => 'QuoteLike::Backtick',
	ord '\\' => 'Cast',
	ord '_'  => 'Word',
	9        => 'Whitespace',             # A horizontal tab
	10       => 'Whitespace',             # A newline
	12       => 'Whitespace',             # A form feed
	13       => 'Whitespace',             # A carriage return
	32       => 'Whitespace',             # A normal space
);

# The builtins after which perl reads // as the defined-or although it
# expects a term (toke.c UNIDOR: PL_expect = XTERMORDORDOR), so that
# my $x = shift // 7 works.  After every other builtin that takes an
# operand a // is an empty match (split //, $s).
my %UNIDOR = map { $_ => 1 } qw{
  getc pop pos readline readlink readpipe shift undef umask
};

sub __TOKENIZER__on_line_start {
	my $t    = $_[1];
	my $line = $t->{line};

	# The body of a format starts on the line after its header
	# (PPI::Tokenizer::_format_declaration), whatever the line holds
	if ( delete $t->{format_pending} ) {
		delete @$t{qw( format_args format_braces )};
		$t->_new_token( 'Format', '' );
		return PPI::Token::Format->__TOKENIZER__on_line_start( $t );
	}

	# Can we classify the entire line in one go
	if ( $line =~ /^\s*$/ ) {
		# A whitespace line
		$t->_new_token( 'Whitespace', $line );
		return 0;

	} elsif ( $line =~ /^\s*#/ ) {
		# A comment line
		$t->_new_token( 'Comment', $line );
		$t->_finalize_token;
		return 0;

	} elsif ( $line =~ /^=(\w+)/ ) {
		# A Pod tag... change to pod mode
		$t->_new_token( 'Pod', $line );
		if ( $1 eq 'cut' ) {
			# This is an error, but one we'll ignore
			# Don't go into Pod mode, since =cut normally
			# signals the end of Pod mode
		} else {
			$t->{class} = 'PPI::Token::Pod';
		}
		return 0;

	} elsif ( $line =~ /^use v6\-alpha\;/ ) {
		# Indicates a Perl 6 block. Make the initial
		# implementation just suck in the entire rest of the
		# file.
		my @perl6;
		while ( 1 ) {
			my $line6 = $t->_get_line;
			last unless defined $line6;
			push @perl6, $line6;
		}
		push @{ $t->{perl6} }, join '', @perl6;

		# We only sucked in the block, we don't actually do
		# anything to the "use v6..." line. So return as if
		# we didn't find anything at all.
		return 1;
	}

	1;
}

# Is the ' at the cursor the start of a sub's NAME (sub 'Hello'_he_said)?
# Only right after the word sub (not a method named sub), and only when a
# whole name follows: the separator, then a word, and more parts.
sub __sub_name_expected {
	my $t = shift;
	pos $t->{line} = $t->{line_cursor};
	return 0 if $t->{line} !~ m/\G'(?!\d)\w/gc;
	my ( $prev, $before ) = $t->_previous_significant_tokens(2);
	return 0 if !$prev or !$prev->isa('PPI::Token::Word') or $prev->content ne 'sub';
	return 0 if $before and $before->isa('PPI::Token::Operator') and $before->content eq '->';
	return 1;
}

sub __TOKENIZER__on_char {
	my $t    = $_[1];
	my $c = substr $t->{line}, $t->{line_cursor}, 1;
	my $char = ord $c;

	# Do we definitely know what something is?
	return $COMMITMAP{$char}->__TOKENIZER__commit($t) if $COMMITMAP{$char};

	# A sub's name may open with the old package separator ':
	# sub 'Hello'_he_said is sub main'Hello'_he_said (perl reads a name
	# after sub, toke.c yyl_sub, and ' separates its parts).
	return 'PPI::Token::Word'->__TOKENIZER__commit_quoted_name($t)
	  if $char == 39 and __sub_name_expected($t);

	# Handle the simple option first
	return $CLASSMAP{$char} if $CLASSMAP{$char};

	if ( $char == 40 ) {  # $char eq '('
		# Finalise any whitespace token...
		$t->_finalize_token if $t->{token};

		# Is this the beginning of a sub prototype?
		# We are a sub prototype IF
		# 1. The previous significant token is a bareword.
		# 2. The one before that is the word 'sub'.
		# 3. The one before that is a 'structure'

		return 'Structure' if $t->_current_token_has_signatures_active;

		my @tokens = $t->_previous_significant_tokens(3);

		# A normal subroutine declaration
		my $p1 = $tokens[1];
		my $p2 = $tokens[2];
		if (
			$tokens[0]
			and
			$tokens[0]->isa('PPI::Token::Word')
			and
			$p1
			and
			$p1->isa('PPI::Token::Word')
			and
			$p1->content eq 'sub'
			and (
				not $p2
				or
				$p2->isa('PPI::Token::Structure')
				or
				$p2->isa('PPI::Token::Format')   # a statement starts after a format body
				or (
					$p2->isa('PPI::Token::Whitespace')
					and
					$p2->content eq ''
				)
				or (
					# Lexical subroutine
					$p2->isa('PPI::Token::Word')
					and
					$p2->content =~ /^(?:my|our|state)$/
				)
			)
		) {
			# This is a sub prototype
			return 'Prototype';
		}

		# A prototyped anonymous subroutine
		my $p0 = $tokens[0];
		if ( $p0 and $p0->isa('PPI::Token::Word') and $p0->content eq 'sub'
			# Maybe it's invoking a method named 'sub'
			and not ( $p1 and $p1->isa('PPI::Token::Operator') and $p1->content eq '->')
		) {
			return 'Prototype';
		}

		# This is a normal open bracket
		return 'Structure';

	} elsif ( $char == 60 ) { # $char eq '<'
		# Finalise any whitespace token...
		$t->_finalize_token if $t->{token};

		# This is either "less than" or "readline quote-like"
		# Do some context stuff to guess which.
		my $prev = $t->_last_significant_token;

		# In the filehandle slot of print $fh LIST (and sort's comparator
		# slot, sort $by LIST) a < glued to an identifier start opens a
		# readline (toke.c, case '$': XTERM there): print $fh <DATA>,
		# sort $by <FH>.  Before a $ or a digit it stays the less-than.
		return 'QuoteLike::Readline'
		  if $prev and $prev->isa('PPI::Token::Symbol')
		  and $t->_after_scalar_filehandle
		  and substr( $t->{line}, $t->{line_cursor} + 1, 1 ) =~ /\A[A-Za-z_]\z/
		  and _closed_angle($t);

		# The most common group of less-thans are used like
		# $foo < $bar
		# 1 < $bar
		# $#foo < $bar
		return 'Operator' if $prev and $prev->isa('PPI::Token::Symbol');
		return 'Operator' if $prev and $prev->isa('PPI::Token::Magic');
		return 'Operator' if $prev and $prev->isa('PPI::Token::Number')
		  and !$t->_term_expected;   # use Mod 1.2 <a b>: the import list
		return 'Operator' if $prev and $prev->isa('PPI::Token::ArrayIndex');

		# If it is <<... it's a here-doc instead
		my $next_char = substr( $t->{line}, $t->{line_cursor} + 1, 2 );
		return 'Operator' if $next_char =~ /<[^>]/;

		# Where perl expects a term -- after an operator, and after a
		# builtin that takes an operand: print <FH>, sort <*.pl>,
		# return <$fh>, $s .= <STDIN> -- a closed <...> is a readline or a
		# glob, whatever it holds (toke.c yyl_leftpointy: PL_expect is not
		# XOPERATOR).  A block's } is decided below.
		return 'QuoteLike::Readline'
		  if _closed_angle($t)
		  and not ( $prev and $prev->isa('PPI::Token::Structure') and $prev->content eq '}' )
		  and $t->_term_expected;

		return 'Operator' if not $prev;

		# The most common group of readlines are used like
		# while ( <...> )
		# while <>;
		my $prec = $prev->content;
		return 'QuoteLike::Readline'
			if ( $prev->isa('PPI::Token::Structure') and $prec eq '(' )
			or ( $prev->isa('PPI::Token::Structure') and $prec eq ';' )
			or ( $prev->isa('PPI::Token::Word')      and $prec eq 'while' )
			or ( $prev->isa('PPI::Token::Operator')  and $prec eq '=' )
			or ( $prev->isa('PPI::Token::Operator')  and $prec eq ',' );

		if ( $prev->isa('PPI::Token::Structure') and $prec eq '}' ) {
			# Could go either way... do a regex check
			# $foo->{bar} < 2;
			# grep { .. } <foo>;
			pos $t->{line} = $t->{line_cursor};
			if ( $t->{line} =~ m/\G<(?!\d)\w+>/gc ) {
				# Almost definitely readline
				return 'QuoteLike::Readline';
			}

			# After the } of a block that opens a statement or follows a
			# word (map { ... } <op/*>, grep { ... } <$fh>) perl expects a
			# term, so a closed <...> is a readline or a glob, whatever it
			# holds.  After a subscript's } the < compares.
			return 'QuoteLike::Readline'
			  if _closed_angle($t)
			  and $t->_after_statement_block;
		}

		# Otherwise, we guess operator, which has been the default up
		# until this more comprehensive section was created.
		return 'Operator';

	} elsif ( $char == 47 ) { #  $char eq '/'
		# Finalise any whitespace token...
		$t->_finalize_token if $t->{token};

		# This is either a "divided by" or a "start regex"
		# Do some context stuff to guess ( ack ) which.
		# Hopefully the guess will be good enough.
		my $prev = $t->_last_significant_token;

		# Or as the very first thing in a file
		return 'Regexp::Match' if not $prev;

		my $prec = $prev->content;

		# Most times following an operator, we are a regex.
		# This includes cases such as:
		# ,  - As an argument in a list 
		# .. - The second condition in a flip flop
		# =~ - A bound regex
		# !~ - Ditto
		# But after a postfix ++ or -- a term has ended: $i++ / 2 divides
		return 'Operator' if $prev->isa('PPI::Token::Operator') and $t->_after_term;
		return 'Regexp::Match' if $prev->isa('PPI::Token::Operator');

		# After a symbol a term has ended -- except in the filehandle slot
		# of print $fh LIST, where a / with no space, = or / after it
		# starts the list (toke.c, case '$': print $fh /.../)
		if ( $prev->isa('PPI::Token::Symbol') ) {
			return 'Operator' if !$t->_after_scalar_filehandle;
			return substr( $t->{line}, $t->{line_cursor} + 1, 1 ) =~ m{\A[^\s=/]\z}
				? 'Regexp::Match' : 'Operator';
		}
		if ( $prec eq ']' and $prev->isa('PPI::Token::Structure') ) {
			return 'Operator';
		}

		# After another number
		return 'Operator' if $prev->isa('PPI::Token::Number');

		# After an opening bracket or a ; perl expects a term -- the first
		# element of a list, of an anonymous array or hash, a subscript's
		# index, a statement -- and a / starts a match there: ( /x/ ),
		# [ /b/g ], $a[ /x/ ? 0 : 1 ], { /x/ and ... }.  _term_expected
		# answers it with the < arm's table; a block's } is decided below.
		return 'Regexp::Match'
			if $prev->isa('PPI::Token::Structure') and $prec ne '}'
			and $t->_term_expected;

		# After the body of a format a statement starts
		return 'Regexp::Match' if $prev->isa('PPI::Token::Format');

		# After the } of a block that opens a statement or follows a word
		# (BEGIN { } /x/, grep { } /x/), a term starts
		return 'Regexp::Match' if $t->_after_statement_block;

		# After a builtin that takes an operand perl expects a term, and a
		# / starts a match (toke.c yyl_slash: scan_pat where PL_expect is
		# not XOPERATOR) -- print /x/, 1 while /x/g, sin /;/, split /,/.
		# Except a // after a builtin whose operand may be left out:
		# perl expects a term or the defined-or there (XTERMORDORDOR,
		# toke.c UNIDOR), so my $x = shift // 7 is the defined-or.  After
		# a method name, a builtin that takes no operand (time / 2) or a
		# user's word _term_expected says no, and the / divides.
		if ( $prev->isa('PPI::Token::Word') and $t->_term_expected ) {
			( my $word = $prec ) =~ s/^CORE:://;
			return 'Operator' if $UNIDOR{$word}
				and substr( $t->{line}, $t->{line_cursor} + 1, 1 ) eq '/';
			return 'Regexp::Match';
		}

		# What about the char after the slash? There's some things
		# that would be highly illogical to see if it's an operator.
		my $next_char = substr $t->{line}, $t->{line_cursor} + 1, 1;
		if ( defined $next_char and length $next_char ) {
			if ( $next_char =~ /(?:\^|\[|\\)/ ) {
				return 'Regexp::Match';
			}
		}

		# Otherwise... erm... assume operator?
		# Add more tests here as potential cases come to light
		return 'Operator';

	} elsif ( $char == 120 ) { # $char eq 'x'
		# Could be a word, the x= operator, the x operator
		# followed by whitespace, or the x operator without any
		# space between itself and its operand, e.g.: '$a x3',
		# which is the same as '$a x 3'.  _current_x_is_operator
		# assumes we have a complete 'x' token, but we don't
		# yet.  We may need to split this x character apart from
		# what follows it.
		pos $t->{line} = $t->{line_cursor} + 1;
		if ( $t->_current_x_is_operator( scalar $t->{line} =~ m/\G\d/ ) ) {
			pos $t->{line} = $t->{line_cursor} + 1;
			return 'Operator' if $t->{line} =~ m/\G(?:
				\d  # x op with no whitespace e.g. 'x3'
				(?!\w*\s*\()  # but not a call, x3(): a number is
				              # never followed by an opening paren
				|
				(?!(  # negative lookahead
					=>  # not on left of fat comma
					|
					\w  # not a word like "xyzzy"
					|
					\s  # not x op plus whitespace
				))
			)/gcx;
		}

		# Otherwise, commit like a normal bareword, including x
		# operator followed by whitespace.
		return PPI::Token::Word->__TOKENIZER__commit($t);

	} elsif ( $char == 45 ) { # $char eq '-'
		# Look for an obvious operator operand context
		my $context = $t->_opcontext;
		if ( $context eq 'operator' and !$t->_minus_starts_term ) {
			return 'Operator';
		} else {
			# More logic needed
			return 'Unknown';
		}

	} elsif ( $char >= 128 ) { # Outside ASCII
		return 'PPI::Token::Word'->__TOKENIZER__commit($t) if $c =~ /\w/;
		return 'Whitespace' if $c =~ /\s/;
	}


	# All the whitespaces are covered, so what to do
	### For now, die
	PPI::Exception->throw("Encountered unexpected character '$char'");
}

# True when the < at the tokenizer's cursor is closed by a > later on the
# line: <>, or a < whose next character is not <, > or = (perl's
# scan_inputsymbol reads to the first >, so whitespace inside counts as
# any other character: < a b > is glob(" a b "), the words a and b).
sub _closed_angle {
	my $t = shift;
	pos $t->{line} = $t->{line_cursor};
	return $t->{line} =~ m/\G<(?:>|[^<>=][^<>]*>)/gc;
}

sub __TOKENIZER__on_line_end {
	$_[1]->_finalize_token if $_[1]->{token};
}

1;

=pod

=head1 SUPPORT

See the L<support section|PPI/SUPPORT> in the main module.

=head1 AUTHOR

Adam Kennedy E<lt>adamk@cpan.orgE<gt>

=head1 COPYRIGHT

Copyright 2001 - 2011 Adam Kennedy.

This program is free software; you can redistribute
it and/or modify it under the same terms as Perl itself.

The full text of the license can be found in the
LICENSE file included with this module.

=cut
