package    #
  DepReqs::Status;

use 5.020;
use strictures 2;
use experimental qw( signatures postderef );

use Exporter 'import';
use IO::All;

our @EXPORT_OK = 'read_status';

=head1 NAME

DepReqs::Status - read the status logs of Test::DependentModules

=head1 SYNOPSIS

    use lib 'xt';
    use DepReqs::Status 'read_status';

    my $status = read_status("status.txt");
    print $status->{"Perl-Critic"};    # PASS, WARN, FAIL or UNKNOWN

=head2 read_status $file

Returns a hashref with the status of each dist, by the dist's name without its
version.

=cut

sub read_status ($file) {
	my %status;
	for my $line ( io($file)->chomp->slurp ) {
		next unless    #
		  my ( $status, $id ) = $line =~ /^(\w+)(?: \(TODO.*?\))?: (\S+)/;
		$status{ dist_name($id) } = $status;
	}
	return \%status;
}

sub dist_name ($base_id) { $base_id =~ s/-v?[\d._]+(?:-TRIAL)?$//r }

1;
