{-# LANGUAGE GeneralizedNewtypeDeriving #-}
{-# LANGUAGE DerivingStrategies #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE StrictData #-}

module Hodge.Domain.Types
    ( NodeIdentifier(..)
    , EdgeIdentifier(..)
    , FlowAmount
    , EdgeWeight
    , PotentialValue
    , SolverConfig(..)
    , defaultSolverConfig
    , SolverDiagnostics(..)
    , zeroSolverDiagnostics
    , ErrorCode(..)
    , errorCodeText
    , ValidationError(..)
    , InternalEdge(..)
    , ComputationalGraph(..)
    , Triangle(..)
    , CalculatedTriangleResult(..)
    , EnergyBreakdown(..)
    , CalculatedEdgeResult(..)
    , rotationalComponent
    , CalculatedNodeResult(..)
    , SimulationResult(..)
    , PairwiseComparison(..)
    , RankingEntry(..)
    , HodgeRankMetrics(..)
    , HodgeRankResult(..)
    ) where

import Data.Map.Strict (Map)
import Data.Text (Text)

-- | Unique ID for a node in the graph.
newtype NodeIdentifier = NodeIdentifier Int
    deriving stock (Show, Eq, Ord)
    deriving newtype (Num, Integral, Real, Enum)

-- | Unique ID for an edge in the graph.
newtype EdgeIdentifier = EdgeIdentifier Int
    deriving stock (Show, Eq, Ord)
    deriving newtype (Num, Integral, Real, Enum)

-- | Scalar amount of flow passing through an edge.
type FlowAmount = Double

-- | Strictly positive weight associated with an edge.
type EdgeWeight = Double

-- | Scalar potential value associated with a node.
type PotentialValue = Double

-- | Configuration for the Preconditioned Conjugate Gradient solver.
data SolverConfig = SolverConfig
    { solverTolerance     :: !Double
    , solverMaxIterations :: !(Maybe Int)
    } deriving (Show, Eq)

-- | Default solver settings from the 0.2.0.0 technical specification.
defaultSolverConfig :: SolverConfig
defaultSolverConfig = SolverConfig
    { solverTolerance     = 1e-10
    , solverMaxIterations = Nothing
    }

-- | Numerical convergence diagnostics for an iterative linear solve.
data SolverDiagnostics = SolverDiagnostics
    { solverIterations  :: !Int
    , solverConverged   :: !Bool
    , solverResidualInf :: !Double
    , solverResidualL2  :: !Double
    } deriving (Show, Eq)

-- | Diagnostics for a trivial zero-iteration exact solve.
zeroSolverDiagnostics :: SolverDiagnostics
zeroSolverDiagnostics = SolverDiagnostics
    { solverIterations  = 0
    , solverConverged   = True
    , solverResidualInf = 0.0
    , solverResidualL2  = 0.0
    }

-- | Machine-readable error codes for decoding and semantic validation.
data ErrorCode
    = JsonDecodeError
    | EmptyGraph
    | DuplicateNodeId
    | DuplicateEdgeId
    | UnknownEndpoint
    | NonFiniteFlow
    | InvalidWeight
    | SelfComparison
    | InvalidSolverConfig
    deriving (Show, Eq, Ord, Enum, Bounded)

-- | Canonical wire representation for 'ErrorCode'.
errorCodeText :: ErrorCode -> Text
errorCodeText JsonDecodeError     = "JSON_DECODE_ERROR"
errorCodeText EmptyGraph          = "EMPTY_GRAPH"
errorCodeText DuplicateNodeId     = "DUPLICATE_NODE_ID"
errorCodeText DuplicateEdgeId     = "DUPLICATE_EDGE_ID"
errorCodeText UnknownEndpoint     = "UNKNOWN_ENDPOINT"
errorCodeText NonFiniteFlow       = "NON_FINITE_FLOW"
errorCodeText InvalidWeight       = "INVALID_WEIGHT"
errorCodeText SelfComparison      = "SELF_COMPARISON"
errorCodeText InvalidSolverConfig = "INVALID_SOLVER_CONFIG"

-- | Structured validation error carrying a machine-readable code and message.
data ValidationError = ValidationError
    { validationErrorCode    :: !ErrorCode
    , validationErrorMessage :: !Text
    } deriving (Show, Eq)

-- | Internal representation of a directed weighted edge with metadata.
data InternalEdge = InternalEdge
    { edgeIdentifier  :: EdgeIdentifier  -- ^ Unique ID for the edge
    , sourceNode      :: NodeIdentifier  -- ^ Origin node of the flow
    , destinationNode :: NodeIdentifier  -- ^ Target node of the flow
    , currentFlow     :: FlowAmount      -- ^ Raw flow magnitude
    , edgeWeight      :: EdgeWeight      -- ^ Strictly positive edge weight
    } deriving (Show, Eq)

-- | A graph represented as an adjacency map of outgoing edges.
newtype ComputationalGraph = ComputationalGraph (Map NodeIdentifier [InternalEdge])
    deriving (Show, Eq)

-- | Oriented 2-simplex (clique triangle) with canonical vertex ordering
-- @a < b < c@ and boundary traversal @a -> b -> c -> a@.
data Triangle = Triangle
    { triangleNodeA  :: !NodeIdentifier
    , triangleNodeB  :: !NodeIdentifier
    , triangleNodeC  :: !NodeIdentifier
    , triangleEdgeAB :: !EdgeIdentifier
    , triangleSignAB :: !Double -- ^ +1.0 if stored @a -> b@, -1.0 if stored @b -> a@
    , triangleEdgeBC :: !EdgeIdentifier
    , triangleSignBC :: !Double -- ^ +1.0 if stored @b -> c@, -1.0 if stored @c -> b@
    , triangleEdgeCA :: !EdgeIdentifier
    , triangleSignCA :: !Double -- ^ +1.0 if stored @c -> a@, -1.0 if stored @a -> c@
    } deriving (Show, Eq, Ord)

-- | Computed curl quantities on a canonical 2-simplex @(a, b, c)@.
data CalculatedTriangleResult = CalculatedTriangleResult
    { triangleNodes         :: !(NodeIdentifier, NodeIdentifier, NodeIdentifier)
    , triangleCurlPotential :: !Double -- ^ 2-cochain potential @psi_tau@ solving @L_2 psi = d_1 f@
    , triangleFlowCurl      :: !Double -- ^ Raw circulation @(d_1 f)_tau@ around @a -> b -> c -> a@
    } deriving (Show, Eq)

-- | Weighted squared norm breakdown satisfying the Pythagorean Energy Law:
-- @totalEnergy == gradientEnergy + curlEnergy + harmonicEnergy@.
data EnergyBreakdown = EnergyBreakdown
    { totalEnergy    :: !Double
    , gradientEnergy :: !Double
    , curlEnergy     :: !Double
    , harmonicEnergy :: !Double
    , gradientRatio  :: !Double
    , curlRatio      :: !Double
    , harmonicRatio  :: !Double
    } deriving (Show, Eq)

-- | Resulting three-term physical components for a specific edge.
data CalculatedEdgeResult = CalculatedEdgeResult
    { resultEdgeIdentifier :: EdgeIdentifier -- ^ ID of the processed edge
    , resultSource         :: NodeIdentifier -- ^ Source node
    , resultTarget         :: NodeIdentifier -- ^ Target node
    , resultOriginalFlow   :: FlowAmount     -- ^ Raw input flow @f_e@
    , resultEdgeWeight     :: EdgeWeight     -- ^ Positive edge weight @w_e@
    , gradientComponent    :: FlowAmount     -- ^ Exact irrotational component @(d_0 phi)_e@
    , curlComponent        :: FlowAmount     -- ^ Coexact local cyclic component @(d_1^* psi)_e@
    , harmonicComponent    :: FlowAmount     -- ^ Doubly-free global cyclic component
    } deriving (Show, Eq)

-- | Total solenoidal (divergence-free) residual @f_curl + f_harm = f - f_grad@.
rotationalComponent :: CalculatedEdgeResult -> FlowAmount
rotationalComponent r = curlComponent r + harmonicComponent r

-- | Resulting physical state for a specific node after potential resolution.
data CalculatedNodeResult = CalculatedNodeResult
    { resultNodeIdentifier :: NodeIdentifier -- ^ ID of the node
    , divergenceValue      :: FlowAmount     -- ^ Net weighted flow divergence at this node
    , potentialValue       :: PotentialValue -- ^ Scalar potential solved via Poisson
    , nodeComponent        :: Int            -- ^ Zero-based connected component index
    } deriving (Show, Eq)

-- | Aggregated results of a three-term combinatorial Hodge decomposition.
data SimulationResult = SimulationResult
    { nodeResults          :: [CalculatedNodeResult]     -- ^ Per-node results
    , edgeResults          :: [CalculatedEdgeResult]     -- ^ Per-edge 3-term results
    , triangleResults      :: [CalculatedTriangleResult] -- ^ Per-triangle curl results
    , energyBreakdown      :: !EnergyBreakdown           -- ^ Weighted Pythagorean energies & ratios
    , isSystemConservative :: !Bool                      -- ^ True iff curl + harmonic are negligible
    , connectedComponents  :: !Int                       -- ^ Number of connected components
    , triangleCount        :: !Int                       -- ^ Number of 2-simplices |T|
    , potentialDiagnostics :: !SolverDiagnostics         -- ^ L_0 PCG solver diagnostics
    , curlDiagnostics      :: !SolverDiagnostics         -- ^ L_2 PCG solver diagnostics
    , orthogonalityError   :: !Double                    -- ^ Normalized max pairwise W-inner product
    } deriving (Show, Eq)

-- | A single weighted pairwise preference comparison @(u, v, score, weight)@.
-- Positive @comparisonScore@ indicates @comparisonFrom@ is preferred over @comparisonTo@.
data PairwiseComparison = PairwiseComparison
    { comparisonFrom   :: !NodeIdentifier
    , comparisonTo     :: !NodeIdentifier
    , comparisonScore  :: !Double
    , comparisonWeight :: !Double
    } deriving (Show, Eq)

-- | Single ranked item in a HodgeRank global ordering.
data RankingEntry = RankingEntry
    { itemRank      :: !Int            -- ^ 1-based global rank
    , itemId        :: !NodeIdentifier -- ^ Item identifier
    , itemScore     :: !PotentialValue -- ^ Global least-squares score (zero-mean per component)
    , itemComponent :: !Int            -- ^ Zero-based connected component index
    } deriving (Show, Eq)

-- | Global consistency and inconsistency diagnostics for HodgeRank.
data HodgeRankMetrics = HodgeRankMetrics
    { globalConsistency            :: !Double -- ^ R^2 = ||Y_grad||_w^2 / ||Y||_w^2
    , localInconsistency           :: !Double -- ^ eta_local = ||Y_curl||_w^2 / ||Y||_w^2
    , globalInconsistency          :: !Double -- ^ eta_global = ||Y_harm||_w^2 / ||Y||_w^2
    , totalInconsistency           :: !Double -- ^ eta_total = eta_local + eta_global
    , isComparisonGraphConnected   :: !Bool   -- ^ True iff connectedComponents == 1
    , hodgeRankConnectedComponents :: !Int    -- ^ Number of connected components in comparison graph
    } deriving (Show, Eq)

-- | Complete result of HodgeRank pairwise comparison analysis.
data HodgeRankResult = HodgeRankResult
    { hodgeRanking             :: [RankingEntry]             -- ^ Items ordered descending by score
    , hodgeMetrics             :: !HodgeRankMetrics          -- ^ Consistency / inconsistency ratios
    , topInconsistentTriangles :: [CalculatedTriangleResult] -- ^ Highest-curl Condorcet triangles
    , hodgeDecomposition       :: !SimulationResult          -- ^ Underlying 3-term Hodge decomposition
    } deriving (Show, Eq)
