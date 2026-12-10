package PPI::Test::Tree;

=head1 NAME

PPI::Test::Tree - compare the tree PPI parses from a snippet with an expected one

=head1 SYNOPSIS

	use PPI::Test::Tree qw( test_document test_statement );

	test_document 'print 1;', q{
	    Statement
	        Token::Word           print
	        Token::Number             1
	        Token::Structure          ;
	};

=cut

use strict;
use warnings;

use parent 'Exporter';
use B 'perlstring';
use Scalar::Util 'refaddr';
use Test::More;

use PPI::Document ();

our @EXPORT_OK = qw( test_document test_statement );

=head1 test_document $code, $expected, $msg

Parses C<$code> and runs one test, which passes if the parse matches
C<$expected> and serializes back to C<$code>.  C<$msg> defaults to the code,
quoted.

Code that starts with a line break is an indented block, as in a multi-line
string, and is unindented the way C<< <<~ >> does it: the first line break and
a last line of only whitespace are dropped, the whitespace before the first
line is removed from every line, and each line ends in a line break.  Code
that doesn't start with a line break is parsed exactly as given, so a test
about leading whitespace passes it that way.

	test_document q{
	    1 while /(a+b?)x/g;
	    print "next\n";
	}, q{
	    Statement
	    ...
	};

C<$expected> is a tree, either as a string or as an array reference holding
its lines.  A tree has one line per element, in document order: every node,
and every significant token.  A line holds the element's class, with or
without the C<PPI::> prefix, and for a token, after one or more spaces, its
content.  An element's children are indented four spaces deeper than the
element itself.  Blank lines are ignored, and the whitespace before the first
other line is a margin that every line starts with, so a tree can be indented
along with the code that calls it, as in a multi-line string:

	test_statement '$${$ref}', q{
	    Token::Cast        $
	    ...
	};

Content that a plain line can't hold, because it has a line break, a carriage
return, a tab or a non-ASCII character, or starts or ends with whitespace, is
written as a double-quoted Perl string, and a colon after the class marks it:

	    Token::Format:  "\@<<\n\$x\n.\n"

Beyond that, spacing between class and content is free.  The failure
diagnostics print the tree they got laid out like this: the content column
starts right of every class name and is indented by depth as well, and in a
statement that stands in the document or in a block, every token after the
first hangs one level further right.

C<$expected> can also be an array reference of class and content pairs, as
older tests use:

	[ 'PPI::Statement', 'print 1;', 'PPI::Token::Word', 'print', ... ]

Pairs list the significant elements, nodes with their content, and don't
check the nesting.  An array reference is taken as pairs when its first
element is a full class name and nothing else, and its second element doesn't
start with whitespace.

=cut

sub test_document {
	local $Test::Builder::Level = $Test::Builder::Level + 1;
	my ( $code, $expected, $msg ) = @_;
	$code = unindent_code($code);
	$msg  = perlstring $code if !defined $msg;

	my $doc = PPI::Document->new( \$code );
	if ( !$doc ) {
		fail $msg;
		diag 'PPI::Document->new failed: ' . PPI::Document->errstr;
		return;
	}

	my $pairs = is_pairs($expected);
	my ( $margin, @rows, @got, @expected );
	if ($pairs) {
		@got = map { ref($_), $_->content } elements( $doc, 'significant' );
		@expected = @{$expected};
	}
	else {
		@rows = map { tree_row($_) } elements( $doc, 'tree' );
		@got  = map { tree_line($_) } @rows;
		( $margin, @expected ) = parse_tree($expected);
	}
	my $difference = first_difference( \@got, \@expected );
	my $serialized = $doc->serialize;
	return if ok !defined $difference && $serialized eq $code, $msg;

	if ( defined $difference ) {
		my $got    = quoted( $got[$difference] );
		my $wanted = quoted( $expected[$difference] );
		my $what   = ( $pairs ? 'element ' : 'line ' ) . ( $difference + 1 );
		diag "$what differs\n     got: $got\nexpected: $wanted";
		diag $pairs ? explain \@got : "got:\n" . tree_text( $margin, @rows );
	}
	diag 'serializes to ' . perlstring $serialized if $serialized ne $code;
	return;
}

=head1 test_statement $code, $expected, $msg

Like L</test_document>, for code that is a single C<PPI::Statement>.  When
C<$expected> doesn't start with a statement, it lists that statement's
children, and the statement is added around them.

=cut

sub test_statement {
	local $Test::Builder::Level = $Test::Builder::Level + 1;
	my ( $code, $expected, $msg ) = @_;
	$code = unindent_code($code);
	if ( is_pairs($expected) ) {
		$expected = [ 'PPI::Statement', $code, @{$expected} ]
		  if !@{$expected} || $expected->[0] !~ /^PPI::Statement/;
	}
	else {
		my ( $margin, @lines ) = parse_tree($expected);
		@lines = ( 'Statement', map { "    $_" } @lines )
		  if !@lines || $lines[0] !~ /^Statement/;
		$expected = [ map { "$margin$_" } @lines ];
	}
	test_document $code, $expected, $msg;
	return;
}

sub unindent_code {
	my ($code) = @_;
	return $code if $code !~ /\A\n/;
	my @lines = split /\n/, substr( $code, 1 ), -1;
	pop @lines if @lines and $lines[-1] !~ /\S/;
	my ($margin) = $lines[0] =~ /^([ \t]*)/;
	for my $line ( grep { /\S/ } @lines ) {
		$line =~ s/^\Q$margin\E//
		  or die "Code line outside the margin: '$line'\n";
	}
	return join '', map { "$_\n" } @lines;
}

sub is_pairs {
	my ($expected) = @_;
	return 0 if !ref $expected;
	return 1 if !@{$expected};
	return
		 @{$expected} % 2 == 0
	  && $expected->[0] =~ /^PPI::[\w:]+\z/
	  && $expected->[1] !~ /^\s/;
}

sub elements {
	my ( $doc, $which ) = @_;
	my $wanted =
	  $which eq 'tree'
	  ? sub { $_[1]->isa('PPI::Node') or $_[1]->significant }
	  : sub { $_[1]->significant };
	return @{ $doc->find($wanted) || [] };
}

sub quoted {
	my ($line) = @_;
	return defined $line ? perlstring $line : '(none)';
}

sub tree_row {
	my ($element) = @_;
	my ( $depth, $parent ) = ( 0, $element->parent );
	$depth++ while $parent = $parent->parent;
	( my $class = ref $element ) =~ s/^PPI:://;
	return [ $depth, $class ] if !$element->isa('PPI::Token');
	return [ $depth, $class, $element->content, hangs($element) ];
}

sub hangs {
	my ($token) = @_;
	my $statement = $token->parent;
	return 0 if !$statement->isa('PPI::Statement');
	my $container = $statement->parent;
	return 0
	  if $container->isa('PPI::Structure')
	  and !$container->isa('PPI::Structure::Block');
	return refaddr( $statement->schild(0) ) != refaddr($token) ? 1 : 0;
}

sub tree_line {
	my ($row) = @_;
	my ( $depth, $class, $content ) = @{$row};
	return ( '    ' x $depth ) . $class
	  . ( defined $content ? " $content" : '' );
}

sub parse_tree {
	my ($tree) = @_;
	my @lines  = grep { /\S/ } ref $tree ? @{$tree} : split /\n/, $tree;
	return '' if !@lines;
	my ($margin) = $lines[0] =~ /^([ \t]*)/;
	return $margin, map {
		/^\Q$margin\E((?: {4})*)(?:PPI::)?([\w:]+?)(:)?(?: +(.*))?$/
		  or die "Malformed tree line: '$_'\n";
		my ( $indent, $class, $escaped, $content ) = ( $1, $2, $3, $4 );
		$content = unescape($content) if $escaped;
		$indent . $class . ( defined $content ? " $content" : '' );
	} @lines;
}

sub unescape {
	my ($literal) = @_;
	die "Escaped content must be a double-quoted string: '$literal'\n"
	  if !defined $literal or $literal !~ /\A"(?:[^"\\]|\\.)*"\z/s;
	my $content = eval $literal;
	die $@ if $@;
	return $content;
}

sub needs_escape { $_[0] =~ /[\n\r\t]|[^\x00-\x7f]|\A\s|\s\z/ }

sub first_difference {
	my ( $got, $expected ) = @_;
	my $last = $#{$got} > $#{$expected} ? $#{$got} : $#{$expected};
	for my $i ( 0 .. $last ) {
		return $i
		  if !defined $got->[$i]
		  or !defined $expected->[$i]
		  or $got->[$i] ne $expected->[$i];
	}
	return;
}

sub tree_text {
	my ( $margin, @rows ) = @_;
	my @lines = map {
		my ( $depth, $class, $content, $hang ) = @{$_};
		my $escape = defined $content && needs_escape($content);
		[ $depth, $class . ( $escape ? ':' : '' ), $escape ? perlstring($content) : $content, $hang ];
	} @rows;
	my $width = 0;
	for my $line (@lines) {
		my $length = 4 * $line->[0] + length $line->[1];
		$width = $length if $length > $width;
	}
	my $text = '';
	for my $line (@lines) {
		my ( $depth, $class, $content, $hang ) = @{$line};
		my $element = ( '    ' x $depth ) . $class;
		if ( !defined $content ) {
			$text .= "$margin$element\n";
			next;
		}
		my $content_indent = '    ' x ( $depth + $hang );
		$text .= sprintf "%s%-*s  %s%s\n", $margin, $width, $element,
		  $content_indent, $content;
	}
	return $text;
}

1;
