Recipes
=======

A directed sequence
-------------------

The body of ``run()`` is ordinary procedural code, and every member of the test is at hand:

.. code-block:: cpp

    void run() override {
        reset_dut();

        master.write(0x3f800000, /*dest*/ 1, /*user*/ 2);   // returns when the beat is accepted
        scoreboard.expect({0x3ff0000000000000, 1, 2, false});
        master.idle(5);
        master.write(0x40000000, 1, 2, true);
        scoreboard.expect({0x4000000000000000, 1, 2, true});

        end_test(20);   // waits up to 20 cycles for the results, then finishes the checks
    }

``reset_dut(cycles, settle)`` holds the reset for ``cycles`` (4 by default) and waits ``settle`` more cycles after it
(none by default).

A sink that stalls
------------------

After the bench and the name, the third argument of ``axis_sink`` is the data width and the fourth is the probability
that ``ready`` is high in a cycle:

.. code-block:: cpp

    sctb::axis_sink<> output{*this, "out", 64, 0.5};

The device sees back pressure, and so does the master. Leave out ``check_throughput`` and ``check_latency``, which assume
a sink that is always ready. ``output.get_slave().set_ready_probability(p)`` changes it while the test runs.

A device with several streams in
--------------------------------

Make one ``axis_source`` member for each. To put a beat on every stream in the same cycle, call ``put`` on each master
and wait one cycle:

.. code-block:: cpp

    a.put(operand_a, dest, user);
    b.put(operand_b);
    op.put(subtract);
    clk.wait_cycles(1);

``put`` returns at once and ignores ``ready``, so it also drives a stream that has no back pressure. ``write`` is
``put`` followed by the wait for ``ready``. The test of the adder model in
``Components/system/fcore/alu/ip/tb/systemc/adder`` drives three input streams this way.

A check before the end
----------------------

``end_test`` waits for the scoreboards and finishes them. A check that looks at the totals, like ``check_latency``,
goes before it, after ``wait_for_checks`` has let the device empty:

.. code-block:: cpp

    master.idle();
    wait_for_checks(latency + 16);
    sctb::check_latency(scoreboard, latency);
    end_test();

``wait_for_checks`` is also how a test waits for the device to settle in the middle, as the fifo does before it
starts stalling its output.

An AXI or AXI-Lite interface
----------------------------

``axil_driver`` drives an interface the device is a slave of, ``axil_responder`` answers one it is a master of, and
``axi_driver`` and ``axi_responder`` do the same for AXI4. ``axil_boards`` puts a monitor on one of them and hands what
it sees to a scoreboard of writes and one of reads, called ``<name>_writes`` and ``<name>_reads``:

.. code-block:: cpp

    axil_crossbar_model model;
    sctb::axil_driver upstream{*this, "axil_in0"};
    sctb::axil_boards master_boards{*this, "master", model, &axil_crossbar_model::compare,
                                    &axil_crossbar_model::compare_read, upstream};

and the test says what each one has to see before it sends the transaction:

.. code-block:: cpp

    const auto expected = model.write(address, data, strobe);
    master_boards.writes.expect(expected);
    master.write(address, data, strobe);

A part of a test where what reaches the interface can not be expected, like the timeouts of the watchdog, turns the
boards off with a condition: ``boards.only_when([this] {return checking;});``.

A number of interfaces
----------------------

``sctb::array`` makes the interfaces called ``<prefix>0``, ``<prefix>1`` and so on, which is what a shim with numbered
ports has:

.. code-block:: cpp

    sctb::array<sctb::axil_responder> downstream{*this, "axil_out", 8};

    downstream[3].get_slave().set_latency(2);
    for(auto &responder : downstream) responder.get_slave().set_response(sctb::axi_response::okay);

Elements whose arguments differ from one to the other, like the boards of each slave, which watch a different
responder, start from an empty array and are added in the constructor of the test:

.. code-block:: cpp

    sctb::array<sctb::axil_boards> slave_boards;

    // in the constructor
    for(int i = 0; i < 8; i++){
        slave_boards.emplace(*this, "slave" + std::to_string(i), model, &model_type::compare,
                             &model_type::compare_read, downstream[i]);
    }

Results in any order
--------------------

A scoreboard wants the results in the order they were expected. Where the order is a choice of the device, like the
order an arbiter lets its masters through, ``unordered_board`` takes them in any order: every expected result has to
come exactly once. ``axil_unordered_boards`` and ``axi_unordered_boards`` are the boards of an interface made of them.
The test of ``axil_arbiter`` checks its slaves this way.

A test that can hang
--------------------

A device that never answers leaves a blocking call waiting for ever. The bench has a ``timeout``, none by default,
which the test sets in its constructor:

.. code-block:: cpp

    timeout = sc_time(20, SC_MS);

A run that reaches it is reported as an error.

Stages in the waveform
----------------------

``stages`` names the stages of the test in the constructor, and ``stage`` marks where one starts:

.. code-block:: cpp

    // in the constructor
    stages({"reset", "pass_through", "hung_write"});

    // in run()
    stage("pass_through");

See :doc:`/architecture/waveforms`.

The command line
----------------

``vectors(default)`` is the first positional argument, or the default. A test whose argument means something else says
so to the bench, which puts it in the menu of ``--help``:

.. code-block:: cpp

    my_tb(int argc, char *argv[]) : testbench(argc, argv, {{"vectors", "how many vectors each master sends"}}) {}

Any other option is read from ``opts``, see :cpp:class:`options`.

A different kind of check
-------------------------

The scoreboard compares whatever the test gives it, so the expected beat can depend on anything the model knows. A
device with state keeps the state in the model and calls ``expect`` with what the model says. A device that
produces a result per several inputs calls ``expect`` once per result. A check of a kind of its own derives from
:cpp:class:`checker` and registers with ``add_checker``, so ``end_test`` drains and finishes it too.

The type of the beat
--------------------

The endpoints and the checking are templates on the beat, so a test that wants a narrower one says it in the type of
each object that carries it. The test of ``axi_stream/fifo``, a 32 bit stream, does:

.. code-block:: cpp

    using beat = sctb::axis_beat<uint32_t, uint32_t, uint32_t>;

    sctb::axis_source<uint32_t, uint32_t, uint32_t> input{*this, "in", 32};
    sctb::axis_sink<uint32_t, uint32_t, uint32_t> output{*this, "out", 32, 0.5};
    sctb::scoreboard<beat> scoreboard{*this, "axis_fifo", model, &axis_fifo_model::compare};

and the model of the device takes the same beat:

.. code-block:: cpp

    std::string compare(const beat &expected, const beat &actual, uint64_t input) const;

A test that says nothing gets the beat of a bus, ``axis_beat<>``, which is what the other stream tests use. The type is
what the test holds the data in, not the width of the device: the width is still the ``data_bits`` of the stream, and a
beat with bits above it is reported as an error. The library is built for the two, see :doc:`/api/axis` for another one.

A new protocol
--------------

``axis/`` is the model: a bus with named signals, a beat, a master, a slave, a monitor, a function that connects a
model to a bus, and an endpoint that bundles a bus with its master or slave and has a constructor that takes the bench.
A new protocol is the same set in a new folder next to it, and ``trace`` gets an ``add`` for its bus. The SystemVerilog
BFMs in ``Components/Common`` (``axi_lite_BFM.svh``, ``axi_full_bfm.svh``) are the reference for the operations:
``write(address, data)`` and ``read(address)`` should be calls that block until the transaction is done.

Rules to keep:

* Blocking calls wait on ``clk.posedge()`` and can only be called from a thread.
* Monitors and slaves are methods started with ``spawn_every_cycle`` and read the values from before the edge.
* What a monitor sees goes to listeners. A device's reference model is called by the test from its own code.

A new device
------------

A shim, a ``CMakeLists.txt`` with one ``sctb_add_test``, its folder added in the ``CMakeLists.txt`` at the root, a model
and a class derived from ``sctb::testbench``, with ``SCTB_MAIN``. A similar test is the place to start from. When a
third test repeats a piece of a test, move that piece into the library as a function or a small class with one job.
