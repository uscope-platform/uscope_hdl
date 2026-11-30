API reference
=============

Everything is in the ``sctb`` namespace. A test includes ``sctb/testbench.hpp``, which has the whole library. The
headers of the parts, for example ``sctb/axis.hpp`` for all the AXI stream pieces or ``sctb/axis/master.hpp`` for one of
them, are there for code that only needs those.

.. toctree::
   :maxdepth: 1

   bench
   infrastructure
   axis
   axi
   axil
   checking
