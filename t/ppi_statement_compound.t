#!/usr/bin/perl

# Unit testing for PPI::Statement::Compound

use lib 't/lib';
use PPI::Test::pragmas;
use Test::More tests => 58 + ($ENV{AUTHOR_TESTING} ? 1 : 0);

use PPI ();
use Helper qw( safe_new test_document );


TYPE: {
	my $Document = safe_new \<<'END_PERL';
       while (1) { }
       until (1) { }
LABEL: while (1) { }
LABEL: until (1) { }

if (1) { }
unless (1) { }

       for              (@foo) { }
       foreach          (@foo) { }
       for     $x       (@foo) { }
       foreach $x       (@foo) { }
       for     my $x    (@foo) { }
       foreach my $x    (@foo) { }
       for     state $x (@foo) { }
       foreach state $x (@foo) { }
LABEL: for              (@foo) { }
LABEL: foreach          (@foo) { }
LABEL: for     $x       (@foo) { }
LABEL: foreach $x       (@foo) { }
LABEL: for     my $x    (@foo) { }
LABEL: foreach my $x    (@foo) { }
LABEL: for     state $x (@foo) { }
LABEL: foreach state $x (@foo) { }

       for              qw{foo} { }
       foreach          qw{foo} { }
       for     $x       qw{foo} { }
       foreach $x       qw{foo} { }
       for     my $x    qw{foo} { }
       foreach my $x    qw{foo} { }
       for     state $x qw{foo} { }
       foreach state $x qw{foo} { }
LABEL: for              qw{foo} { }
LABEL: foreach          qw{foo} { }
LABEL: for     $x       qw{foo} { }
LABEL: foreach $x       qw{foo} { }
LABEL: for     my $x    qw{foo} { }
LABEL: foreach my $x    qw{foo} { }
LABEL: for     state $x qw{foo} { }
LABEL: foreach state $x qw{foo} { }

       for     (             ;       ;     ) { }
       foreach (             ;       ;     ) { }
       for     ($x = 0       ; $x < 1; $x++) { }
       foreach ($x = 0       ; $x < 1; $x++) { }
       for     (my $x = 0    ; $x < 1; $x++) { }
       foreach (my $x = 0    ; $x < 1; $x++) { }
LABEL: for     (             ;       ;     ) { }
LABEL: foreach (             ;       ;     ) { }
LABEL: for     ($x = 0       ; $x < 1; $x++) { }
LABEL: foreach ($x = 0       ; $x < 1; $x++) { }
LABEL: for     (my $x = 0    ; $x < 1; $x++) { }
LABEL: foreach (my $x = 0    ; $x < 1; $x++) { }
END_PERL

	my $statements = $Document->find('Statement::Compound');
	is( scalar @{$statements}, 50, 'Found the 50 test statements' );

	is( $statements->[0]->type, 'while', q<Type of while is "while"> );
	is( $statements->[1]->type, 'while', q<Type of until is "while"> );
	is( $statements->[2]->type, 'while', q<Type of while with label is "while"> );
	is( $statements->[3]->type, 'while', q<Type of until with label is "while"> );
	is( $statements->[4]->type, 'if',    q<Type of if is "if"> );
	is( $statements->[5]->type, 'if',    q<Type of unless is "if"> );

	foreach my $index (6..37) {
		my $statement = $statements->[$index];
		is( $statement->type, 'foreach', qq<Type is "foreach": $statement> );
	}

	foreach my $index (38..49) {
		my $statement = $statements->[$index];
		is( $statement->type, 'for', qq<Type is "for": $statement> );
	}
}

CONTINUE_AFTER_LOOP: {
	my @block = (
		"PPI::Structure::Block" => "{}",
		"PPI::Token::Structure" => "{",
		"PPI::Token::Structure" => "}",
	);
	my @while = (
		"PPI::Token::Word"           => "while",
		"PPI::Structure::Condition"  => "(1)",
		"PPI::Token::Structure"      => "(",
		"PPI::Statement::Expression" => "1",
		"PPI::Token::Number"         => "1",
		"PPI::Token::Structure"      => ")",
		@block,
	);
	my @continue_statement = (
		"PPI::Statement"        => "continue;",
		"PPI::Token::Word"      => "continue",
		"PPI::Token::Structure" => ";",
	);

	test_document "while (1) {} continue # c\n{}" => [
		"PPI::Statement::Compound" => "while (1) {} continue # c\n{}",
		@while,
		"PPI::Token::Word" => "continue",
		@block,
	];

	test_document "while (1) {} continue;" => [
		"PPI::Statement::Compound" => "while (1) {}",
		@while,
		@continue_statement,
	];
	test_document "L: { 1 } continue;" => [
		"PPI::Statement::Compound" => "L: { 1 }",
		"PPI::Token::Label"        => "L:",
		"PPI::Structure::Block"    => "{ 1 }",
		"PPI::Token::Structure"    => "{",
		"PPI::Statement"           => "1",
		"PPI::Token::Number"       => "1",
		"PPI::Token::Structure"    => "}",
		@continue_statement,
	];
	test_document "{ 1 } continue;" => [
		"PPI::Statement::Compound" => "{ 1 }",
		"PPI::Structure::Block"    => "{ 1 }",
		"PPI::Token::Structure"    => "{",
		"PPI::Statement"           => "1",
		"PPI::Token::Number"       => "1",
		"PPI::Token::Structure"    => "}",
		@continue_statement,
	];

	$TODO = "misparse of the continue block of a bare block as a new statement";
	test_document "{ 1 } continue {} 1;" => [
		"PPI::Statement::Compound" => "{ 1 } continue {}",
		"PPI::Structure::Block"    => "{ 1 }",
		"PPI::Token::Structure"    => "{",
		"PPI::Statement"           => "1",
		"PPI::Token::Number"       => "1",
		"PPI::Token::Structure"    => "}",
		"PPI::Token::Word"         => "continue",
		@block,
		"PPI::Statement"        => "1;",
		"PPI::Token::Number"    => "1",
		"PPI::Token::Structure" => ";",
	];
	undef $TODO;
}
