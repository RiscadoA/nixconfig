# Flight recorder for "the Steam Controller stopped working" reports. While the
# puck is attached, logs one line a second to the journal:
#
#   puck=250 pressed=3 pads=250,0,0
#
# puck:    state reports received from the controller
# pressed: how many of them had a button held
# pads:    events Steam sent to each of its virtual gamepads
#
# puck=0 points at the controller or the link to the puck; reports arriving
# while the pads stay silent point at Steam.
use strict;
use warnings;
use Fcntl;
use IO::Select;

$| = 1;

sub slurp {
    open my $file, '<', $_[0] or return '';
    local $/;
    return <$file> // '';
}

# Device nodes to read, as path => "puck" or the gamepad's number.
sub devices {
    my %found;
    for (glob '/sys/class/hidraw/*') {
        $found{"/dev/$1"} = 'puck'
          if slurp("$_/device/uevent") =~ /Steam Controller Puck/ && m{([^/]+)$};
    }
    for (glob '/sys/class/input/event*') {
        my ($node) = m{([^/]+)$};
        $found{"/dev/input/$node"} = $1
          if slurp("$_/device/name") =~ /X-Box 360 pad (\d)/;
    }
    return %found;
}

my $select = IO::Select->new;
my (%open, %kind, %reports, %pads);
my ($pressed, $idle, $tick) = (0, 0, time);

sub forget {
    my ($handle) = @_;
    $select->remove($handle);
    my ($path) = grep { $open{$_} == $handle } keys %open;
    delete $open{$path};
    delete $kind{ fileno $handle };
    close $handle;
}

while (1) {
    for my $handle ($select->can_read(0.2)) {
        my $size = sysread($handle, my $data, 4096);
        if (!$size) { forget($handle); next }
        my $kind = $kind{ fileno $handle };
        if ($kind ne 'puck') {
            $pads{$kind} += $size / 24;    # sizeof(struct input_event)
        }
        elsif (ord($data) == 0x42) {
            $reports{puck}++;
            $pressed++ if substr($data, 2, 4) ne "\0\0\0\0";
        }
    }
    select(undef, undef, undef, 0.2) unless $select->count;

    next if time == $tick;
    $tick = time;

    my %found = devices();
    for my $path (keys %found) {
        next if $open{$path};
        sysopen(my $handle, $path, O_RDONLY | O_NONBLOCK) or next;
        $open{$path} = $handle;
        $kind{ fileno $handle } = $found{$path};
        $select->add($handle);
    }

    if (grep { $_ eq 'puck' } values %kind) {
        my $count = $reports{puck} // 0;
        my $line = sprintf 'puck=%d pressed=%d pads=%s', $count, $pressed,
          join(',', map { int($pads{$_} // 0) } 0 .. 2);
        # A sleeping controller is logged once, not every second.
        my $silent = !$count && !grep { $_ } values %pads;
        print "$line\n" unless $silent && $idle;
        $idle = $silent;
    }
    (%reports, %pads) = ();
    $pressed = 0;
}
