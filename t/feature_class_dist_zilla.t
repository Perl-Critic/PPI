#!/usr/bin/perl

# PPI keeps parsing class syntax the old way, as plain statements, while
# Dist::Zilla 6.040 or older is loaded: its PkgVersion plugin turns
# "class NAME;" into "package NAME VERSION;" with use_package once PPI parses
# class, and its tests expect PPI not to parse class (rjbs/Dist-Zilla#742).

use lib 't/lib';
use PPI::Test::pragmas;
use Test::More tests => 5 + ( $ENV{AUTHOR_TESTING} ? 1 : 0 );

use PPI ();

sub class_statement_type;

is class_statement_type("use feature 'class';\nclass Foo;\n"),
  "PPI::Statement::Package",
  "class is a package without Dist::Zilla";

OLD_DIST_ZILLA: {
	local $INC{"Dist/Zilla.pm"} = __FILE__;
	local $Dist::Zilla::VERSION = "6.040";
	local $TODO = "class parsing isn't held back for Dist::Zilla yet";
	is class_statement_type("use feature 'class';\nclass Foo;\n"),
	  "PPI::Statement",
	  "class is a plain statement under Dist::Zilla 6.040";
	is class_statement_type("use experimental 'class';\nclass Foo;\n"),
	  "PPI::Statement",
	  "use experimental doesn't turn it on either";
	is class_statement_type("use Feature::Compat::Class;\nclass Foo;\n"),
	  "PPI::Statement",
	  "nor does Feature::Compat::Class";
}

NEWER_DIST_ZILLA: {
	local $INC{"Dist/Zilla.pm"} = __FILE__;
	local $Dist::Zilla::VERSION = "6.041";
	is class_statement_type("use feature 'class';\nclass Foo;\n"),
	  "PPI::Statement::Package",
	  "class is a package under Dist::Zilla 6.041";
}

sub class_statement_type {
	my ($code) = @_;
	my $document = PPI::Document->new( \$code );
	return ref( ( $document->schildren )[1] );
}
