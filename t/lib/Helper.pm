package Helper;

use strict;
use warnings;

use parent 'Exporter';
use Test::More;
use B 'perlstring';
use Data::Dumper ();

use PPI::Document ();
use PPI::Dumper   ();

our @EXPORT_OK = qw(
  check_with
  LAST_DOC
  safe_new
  significant_tokens_are
  strip_ws_padding
  test_document
  test_statement
  test_statement_end
  test_sub_as
);

my $LAST_DOC;

=head1 safe_new @args

	my $doc = safe_new \"use strict";

Creates a PPI::Document object from the arguments and reports errors if
necessary. Can be used to replace most document new calls in the tests for
easier testing.

=cut

sub safe_new {
	local $Test::Builder::Level = $Test::Builder::Level + 1;
	my $Document = PPI::Document->new(@_);
	my $errstr   = PPI::Document->errstr;
	PPI::Document->_clear;
	if ( Test::More->builder->in_todo ) {
		local $TODO = 1;
		fail "no errors";
		fail 'PPI::Document';
		return $Document;
	}
	is( $errstr, '', "no errors" );
	isa_ok $Document, 'PPI::Document';
	return $Document;
}

=head1 check_with

	check_with "1.eqm'bar';", sub {
		is $_->child( 0 )->child( 1 )->content, "eqm'bar",
		  "eqm' bareword after number and concat op is not mistaken for eq";
	};

Creates a document object from the given code and stores it in $_, so the sub
passed in the second argument can quickly run tests on it.

=cut

sub check_with {
	my ( $code, $checker ) = @_;
	local $_ = safe_new \$code;
	return $checker->();
}

=head1 test_statement $code, \@expected, $msg

	test_statement "1;", [ "PPI::Token::Number" => "1", "PPI::Token::Structure" => ";" ];

Parses the code with safe_new and compares the class and content of each
significant element with the pairs in @expected. Unless @expected starts with
a PPI::Statement pair, a PPI::Statement pair for the whole code is put in
front of it. The test is named after $msg, or after the code if it is
undefined. Returns the document, which LAST_DOC returns until the next call.

=cut

sub test_statement {
	my ( $code, $expected, $msg ) = @_;
	local $Test::Builder::Level = $Test::Builder::Level + 1;
	$expected = [ "PPI::Statement", $code, @{$expected} ]
	  if $expected->[0] !~ /^PPI::Statement/;
	return significant_elements_are( $code, $expected, $msg, safe_new \$code );
}

=head1 test_document \@new_args, $code, \@expected, $msg

	test_document [ feature_mods => { signatures => 1 } ], "sub f($x) {}", [ ... ];

Like test_statement, but parses the code with PPI::Document->new, passing
@new_args along, and adds no tests for that and no PPI::Statement pair.
@new_args can be left out.

=cut

sub test_document {
	my $args = ref $_[0] eq "ARRAY" ? shift : [];
	my ( $code, $expected, $msg ) = @_;
	local $Test::Builder::Level = $Test::Builder::Level + 1;
	die explain $@ unless    #
	  my $document = PPI::Document->new( \$code, @{$args} );
	return significant_elements_are( $code, $expected, $msg, $document );
}

sub significant_elements_are {
	my ( $code, $expected, $msg, $document ) = @_;
	local $Test::Builder::Level = $Test::Builder::Level + 1;
	my $elements = $document->find( sub { $_[1]->significant } );
	my @got      = map +( ref $_, $_->content ), @{$elements};
	return pairs_are( $document, \@got, $expected, $code, $msg );
}

sub pairs_are {
	my ( $document, $got, $expected, $code, $msg ) = @_;
	local $Test::Builder::Level = $Test::Builder::Level + 1;
	$LAST_DOC = $document;
	$msg      = perlstring $code if not defined $msg;
	return $document if    #
	  is_deeply $got, $expected, todo_call_line() . $msg;
	diag ">>> $code -- $msg\n";
	diag +PPI::Dumper->new($document)->string;
	diag "GOT: " . one_line_dump($got);
	diag "EXP: " . one_line_dump($expected);
	return $document;
}

# Put the test file's line into the names of TODO tests, so that the "not ok"
# lines of a verbose run show where each one comes from. It is the line
# $Level - 1 frames up from here, because each helper between here and the
# test file raises $Level by one.
sub todo_call_line {
	return "" if not Test::More->builder->in_todo;
	return "l " . ( caller( $Test::Builder::Level - 1 ) )[2] . " - ";
}

sub one_line_dump {
	return Data::Dumper->new( [ $_[0] ] )->Indent(0)->Terse(1)->Useqq(1)->Dump;
}

=head1 LAST_DOC

	test_statement "qw( a b );", [ ... ];
	is_deeply [ LAST_DOC->find_first("PPI::Token::QuoteLike::Words")->literal ], [ "a", "b" ];

Returns the document that the last test_statement, test_document or
significant_tokens_are call parsed, for further checks on it.

=cut

sub LAST_DOC { $LAST_DOC }

=head1 significant_tokens_are $code, \@expected

	significant_tokens_are "1-2", [ Number => 1, Operator => "-", Number => 2 ];

Parses the code with safe_new and compares the class, without its
PPI::Token:: prefix, and the content of each significant token with the
pairs in @expected. The test is named after the code. Returns the document,
which LAST_DOC returns until the next call.

=cut

sub significant_tokens_are {
	my ( $code, $expected ) = @_;
	local $Test::Builder::Level = $Test::Builder::Level + 1;
	my $document = safe_new \$code;
	my @got      = map +( ref($_) =~ /^PPI::Token::(.+)/, $_->content ),
	  grep $_->significant, $document->tokens;
	return pairs_are( $document, \@got, $expected, $code );
}

=head1 test_sub_as $class, $sub, $name, $followed_by

	test_sub_as "PPI::Statement::Scheduled", "sub ", "BEGIN", " {}";

Parses "$sub$name$followed_by" and checks that it is a single reserved
statement of exactly the given class, with the given name, and with a block
if $followed_by contains a }.

=cut

sub test_sub_as {
	my ( $class, $sub, $name, $followed_by ) = @_;
	local $Test::Builder::Level = $Test::Builder::Level + 1;
	my $code     = "$sub$name$followed_by";
	my $document = safe_new \$code;
	my ( $statement, $dummy ) = $document->schildren;
	is ref $statement, $class, "$code: document child is a $class";
	is $dummy,         undef,  "$code: document has exactly one child";
	ok $statement->reserved, "$code: is reserved";
	is $statement->name, $name, "$code: name() correct";

	if ( $followed_by =~ /}/ ) {
		isa_ok $statement->block, "PPI::Structure::Block", "$code: has a block";
	}
	else {
		ok !$statement->block, "$code: has no block";
	}
	return;
}

=head1 test_statement_end $class, $code, \@expected_children

	test_statement_end "PPI::Statement::Sub", "sub f;",
	  [ [ "PPI::Token::Word", "sub" ], [ "PPI::Token::Word", "f" ], [ "PPI::Token::Structure", ";" ] ];

Parses the code with " 999;" behind it, in a subtest named after the code,
and checks that the code is one statement of the given class, that its
significant children have the given classes and contents, and that the 999
starts a statement of its own.

=cut

sub test_statement_end {
	my ( $class, $code, $expected_children ) = @_;
	local $Test::Builder::Level = $Test::Builder::Level + 1;
	subtest "'$code'" => sub {
		my $document = safe_new \"$code 999;";
		my ( $statement, $next ) = $document->schildren;
		is scalar( $document->schildren ), 2, "two statements in document";
		isa_ok $statement, $class, "entire code";
		is_deeply [ map [ ref $_, "$_" ], $statement->schildren ],
		  $expected_children, "$code tokens as expected";
		isa_ok $next, "PPI::Statement", "prior statement end recognized";
		isa_ok eval { $next->schild(0) }, "PPI::Token::Number", "inner code";
		is eval { $next->schild(0) }, "999", "number correct";
	};
	return;
}

=head1 strip_ws_padding $string

Returns the string without its leading and trailing whitespace.

=cut

sub strip_ws_padding {
	my ($string) = @_;
	$string =~ s/(^\s+|\s+$)//g;
	return $string;
}

1;
