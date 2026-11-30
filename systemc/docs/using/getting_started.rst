Getting started
===============

Requirements
------------

* Verilator 5.x
* SystemC 3.x, for example ``brew install systemc``
* CMake 3.20 or newer
* a C++17 compiler. SystemC has to be built with the same standard as the testbench, and the Homebrew package is
  built with C++17.
* zlib, and access to GitHub the first time a test is configured, for the waveform writer

Running a test
--------------

All the tests are built from the ``CMakeLists.txt`` at the root of the repository. From there:

.. code-block:: bash

    cmake -S . -B build -G Ninja
    cmake --build build --target fp32_to_fp64
    ./build/fp32_to_fp64

Every test is a target with a name of its own, the executable is ``build/<name>``, and it is also a test of ctest,
which runs every test with its default number of vectors:

.. code-block:: bash

    cmake --build build
    ctest --test-dir build -j 4 --output-on-failure
    ctest --test-dir build -R 'axis_fifo|fp32_to_fp64'

The exit code of a test is 0 when nothing was reported as an error, so the binary can be used from a script or from CI.
The build is Release unless another build type is given, as the simulation is much faster with optimizations.

The command line
----------------

Every test takes the same arguments, and prints them when it is called with ``--help``. The menu also lists what the
test itself takes, which is the number of vectors:

.. code-block:: bash

    ./build/fp32_to_fp64 --help

.. code-block:: text

    Usage: test [vectors] [options]

    Arguments:
      vectors   how many vectors to send, the test has a default

    Options:
      --trace=<file>            write the waveform to file, FST format
      --trace-start=<cycle>     the first cycle that is written, 0 by default
      --trace-cycles=<cycles>   how many cycles are written, all of them by default
      --help, -h                print this menu and exit

.. list-table::
   :header-rows: 1
   :widths: 34 66

   * - Argument
     - Meaning
   * - ``<number>``
     - The number of vectors, for the tests that take one. Every converter test has its own default.
   * - ``--trace=<file>``
     - Write a waveform, see :doc:`/architecture/waveforms`.
   * - ``--trace-start=<cycles>``
     - First cycle that is written, 0 by default.
   * - ``--trace-cycles=<cycles>``
     - Number of cycles that are written, all of them by default.
   * - ``--help``, ``-h``
     - Print the menu and exit, without running the simulation.

.. code-block:: bash

    ./build/fp32_to_fp64 2000 --trace=wave.fst --trace-start=100 --trace-cycles=40

Open the file with GTKWave or Surfer.

Where things are
----------------

.. code-block:: text

    CMakeLists.txt            the project of all the tests: one add_subdirectory() for each
    systemc/
        CMakeLists.txt        the sctb library
        cmake/sctb.cmake      sctb_add_test(), what the CMakeLists.txt of a test calls
        includes/sctb/        declarations, testbench.hpp is the one header a test includes
        src/                  definitions, same layout
        docs/                 this documentation

Everything specific to a device is next to the device, in a ``tb/systemc`` folder beside its other testbenches: the
shim, the test and a ``CMakeLists.txt`` that says what they are made of.

Building this documentation
---------------------------

.. code-block:: bash

    pip install sphinx sphinx-rtd-theme
    sphinx-build -b html docs docs/_build/html
