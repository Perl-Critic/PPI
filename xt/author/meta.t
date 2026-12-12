#!/usr/bin/perl

# Test that our META.yml file matches the current specification.

use strict;
BEGIN {
	$|  = 1;
	$^W = 1;
}

use Test::More;
use Test::CPAN::Meta 0.17;

meta_yaml_ok();
