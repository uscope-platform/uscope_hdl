Writing a test
==============

This follows the test of ``fp_fp32_to_fp64``, a pipelined converter with one stream in and one stream out. The code
shown is included from the repository, so it is what runs. The files are in
``Components/system/floating_point_ip/fp32_to_fp64/tb/systemc``.

1. The shim
-----------

The device has ``axi_stream`` interface ports and a Verilated top module has plain ports, so the device is instantiated
in a wrapper with plain ports named ``<stream>_valid``, ``_ready``, ``_data``, ``_dest``, ``_user`` and ``_tlast``.
The ports of the shim have the width of the streams, ``sctb`` adapts to them, see :doc:`/architecture/verilator_boundary`. The
clock and the reset are the ports ``clock`` and ``reset``, which the bench connects.

.. literalinclude:: ../../../Components/system/floating_point_ip/fp32_to_fp64/tb/systemc/fp_fp32_to_fp64_shim.sv
   :language: systemverilog
   :start-at: // fp_fp32_to_fp64 with plain ports

2. The build
------------

.. literalinclude:: ../../../Components/system/floating_point_ip/fp32_to_fp64/tb/systemc/CMakeLists.txt
   :language: cmake
   :start-at: sctb_add_test(

``sctb_add_test`` is in ``systemc/cmake/sctb.cmake``. It verilates the shim and the RTL into a SystemC model with
``interfaces_no_timing.sv``, FST tracing and the usual flags, builds the test, links it with ``sctb`` and makes it a ctest
test. The shim is ``<TOP>.sv`` next to the ``CMakeLists.txt``. ``SCTB_COMPONENTS`` is the ``Components`` folder, and
``INCLUDES`` and ``VERILATOR_ARGS`` (for example a ``-G`` parameter) are there for the tests that need them. The name of
the target is the name of the test, and has to be unique in the repository.

The folder is added to the build with one line in the ``CMakeLists.txt`` at the root of the repository:

.. code-block:: cmake

    add_subdirectory(Components/system/floating_point_ip/fp32_to_fp64/tb/systemc)

3. The model of the device
--------------------------

A plain class that says what the device does. For this test it has:

* ``generate(rng)``: a random input, biased towards the cases that matter (denormals, infinities, NaNs, the edges of
  the exponent range), because random words almost never hit them
* ``reference(input)``: the expected output bits, here the ``float`` to ``double`` conversion of the C++ compiler
* ``matches(got, expected)`` and ``compare(...)``: what counts as equal and how a difference is described
* ``classify(input)`` and ``get_class_names()``: which coverage bin an input belongs to

4. The test
-----------

The test is a class derived from ``sctb::testbench`` of the model Verilator made, and its only include besides the
model is ``sctb/testbench.hpp``:

.. literalinclude:: ../../../Components/system/floating_point_ip/fp32_to_fp64/tb/systemc/test.cpp
   :language: cpp
   :start-at: /// Reset, a stream
   :end-before: SCTB_MAIN

The bench gives the test the clock ``clk``, the reset, the device ``dut`` with its clock and reset connected, and the
waveform. The members are the rest, and each one takes the bench as its first argument:

* ``axis_source`` and ``axis_sink`` connect their bus to the ports of ``dut`` called ``in_*`` and ``out_*`` and add it
  to the waveform
* the scoreboard takes its clock period from the bench and registers with it, and ``watch(output)`` hands it every
  result the sink receives
* the coverpoint goes in the coverage of the bench

``run()`` is the test, run as a thread once the simulation starts. It resets the device, sends the inputs, says for
each one what must come out and waits with ``wait_for_checks`` for the pipeline to empty, so that ``check_latency``
looks at every result. ``end_test()`` finishes every registered scoreboard, reports the coverage and how many results
each scoreboard checked, and ends the simulation.

The members are made in the order they are declared, so the model comes before the scoreboard that refers to it, and
everything a member uses has to be declared above it.

5. The main
-----------

.. literalinclude:: ../../../Components/system/floating_point_ip/fp32_to_fp64/tb/systemc/test.cpp
   :language: cpp
   :start-at: SCTB_MAIN

``SCTB_MAIN`` writes ``sc_main``: it makes the test, which builds everything before the simulation starts as SystemC
requires, starts ``run()`` and runs the simulation until ``run()`` ends it, or until the ``timeout`` of the bench, then
closes the model and returns the exit code. The test has nothing else to write, the signals inside the device are in the
waveform as well, see :doc:`/architecture/waveforms`.
