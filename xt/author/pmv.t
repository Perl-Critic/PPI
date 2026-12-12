#!/usr/bin/perl

# Test that our declared minimum Perl version matches our syntax

use strict;
BEGIN {
        $|  = 1;
        $^W = 1;
}

use Test::More;
use File::Find::Rule 0.32;
use File::Find::Rule::Perl 1.09;
use Perl::MinimumVersion 1.25;
use Test::MinimumVersion 0.101080;

all_minimum_version_from_metayml_ok( {
	paths => [
		grep
          { !/14_charsets\.t/ and !/24_v6\// and !/xt\// and !/Token\/Data\.pm/ }
          File::Find::Rule->perl_file->in('.')
	],
} );
